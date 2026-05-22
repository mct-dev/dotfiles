local focusKeys = { "ctrl", "alt" }
local spaceKeys = { "ctrl", "alt", "shift" }
local cycleTimeoutSeconds = 1.25

pcall(function()
  hs.ipc.cliInstall()
end)

pcall(function()
  hs.autoLaunch(true)
end)

if _G.windowFocusPoller then
  pcall(function()
    _G.windowFocusPoller:stop()
  end)
  _G.windowFocusPoller = nil
end

if _G.windowFocusCallback then
  pcall(function()
    hs.window.filter.default:unsubscribe(hs.window.filter.windowFocused, _G.windowFocusCallback)
  end)
  _G.windowFocusCallback = nil
end

local lastFocusedWindowByScreen = {}
local spaceSwitchTimer = nil
local cycleState = {
  screenId = nil,
  ids = nil,
  index = nil,
  expiresAt = 0,
}

local function protectedCall(fn, ...)
  local ok, result = pcall(fn, ...)
  if ok then
    return result
  end
  return nil
end

local function windowIsUsable(window)
  if not window then
    return false
  end

  local visible = protectedCall(function()
    return window:isVisible()
  end)
  if not visible then
    return false
  end

  local minimized = protectedCall(function()
    return window:isMinimized()
  end)
  if minimized then
    return false
  end

  local standard = protectedCall(function()
    return window:isStandard()
  end)
  if standard == false then
    return false
  end

  return protectedCall(function()
    return window:screen()
  end) ~= nil
end

local function currentScreen()
  local window = hs.window.focusedWindow()
  local windowScreen = window and protectedCall(function()
    return window:screen()
  end)
  if windowScreen then
    return windowScreen
  end

  return hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
end

local function hasMultipleScreens()
  return #hs.screen.allScreens() > 1
end

local function windowsOnScreen(screen)
  local windows = {}
  if not screen then
    return windows
  end

  local screenId = screen:id()
  for _, window in ipairs(hs.window.orderedWindows()) do
    if windowIsUsable(window) then
      local windowScreen = window:screen()
      if windowScreen and windowScreen:id() == screenId then
        table.insert(windows, window)
      end
    end
  end

  return windows
end

local function findWindowIndex(windows, windowId)
  if not windowId then
    return nil
  end

  for index, window in ipairs(windows) do
    if window:id() == windowId then
      return index
    end
  end

  return nil
end

local function focusWindow(window)
  if not windowIsUsable(window) then
    return false
  end

  window:focus()
  return true
end

local function centerOfFrame(frame)
  return {
    x = frame.x + (frame.w / 2),
    y = frame.y + (frame.h / 2),
  }
end

local function moveMouseToWindow(window)
  if not windowIsUsable(window) then
    return false
  end

  hs.mouse.absolutePosition(centerOfFrame(window:frame()))
  return true
end

local function moveMouseToScreen(screen)
  if not screen then
    return
  end

  hs.mouse.absolutePosition(centerOfFrame(screen:frame()))
end

local function rememberFocusedWindow(window)
  window = window or hs.window.focusedWindow()
  if not windowIsUsable(window) then
    return
  end

  local screen = window:screen()
  if screen then
    lastFocusedWindowByScreen[screen:id()] = window:id()
  end
end

local function resetCycle()
  cycleState.screenId = nil
  cycleState.ids = nil
  cycleState.index = nil
  cycleState.expiresAt = 0
end

local function idsToWindows(ids, screenId)
  local windows = {}

  for _, id in ipairs(ids or {}) do
    local window = protectedCall(hs.window.get, id)
    if windowIsUsable(window) then
      local screen = window:screen()
      if screen and screen:id() == screenId then
        table.insert(windows, window)
      end
    end
  end

  return windows
end

local function windowIds(windows)
  local ids = {}
  for _, window in ipairs(windows) do
    table.insert(ids, window:id())
  end
  return ids
end

local function cycleWindowOnCurrentScreen(step)
  local screen = currentScreen()
  if not screen then
    return
  end

  local screenId = screen:id()
  local now = hs.timer.secondsSinceEpoch()
  local windows = nil

  if cycleState.screenId == screenId and cycleState.ids and now < cycleState.expiresAt then
    windows = idsToWindows(cycleState.ids, screenId)
  end

  if not windows or #windows == 0 then
    windows = windowsOnScreen(screen)
  end

  if #windows == 0 then
    return
  end

  local focused = hs.window.focusedWindow()
  local focusedId = focused and focused:id() or nil
  local currentIndex = findWindowIndex(windows, focusedId) or cycleState.index or 1
  local targetIndex = ((currentIndex - 1 + step) % #windows) + 1

  cycleState.screenId = screenId
  cycleState.ids = windowIds(windows)
  cycleState.index = targetIndex
  cycleState.expiresAt = now + cycleTimeoutSeconds

  focusWindow(windows[targetIndex])
end

local function screenInDirection(direction)
  local screen = currentScreen()
  if not screen then
    return nil
  end

  if not hasMultipleScreens() then
    return nil
  end

  local target = nil
  if direction == "left" then
    target = screen:toWest()
  elseif direction == "right" then
    target = screen:toEast()
  end

  if target then
    return target
  end

  if direction == "left" then
    return screen:previous()
  end
  return screen:next()
end

local function focusLastWindowOnScreen(screen)
  if not screen then
    return
  end

  local screenId = screen:id()
  local savedWindow = protectedCall(hs.window.get, lastFocusedWindowByScreen[screenId])
  local savedWindowScreen = savedWindow and protectedCall(function()
    return savedWindow:screen()
  end)
  if savedWindowScreen and savedWindowScreen:id() == screenId and focusWindow(savedWindow) then
    moveMouseToWindow(savedWindow)
    resetCycle()
    return
  end

  local windows = windowsOnScreen(screen)
  if #windows > 0 and focusWindow(windows[1]) then
    moveMouseToWindow(windows[1])
    resetCycle()
    return
  end

  moveMouseToScreen(screen)
  hs.alert.show("No focusable window on target monitor")
end

local function runNativeSpaceSwitch(direction, screen)
  moveMouseToScreen(screen)
  local keyCode = direction == "left" and 123 or 124
  local ok, result = hs.osascript.applescript(
    string.format('tell application "System Events" to key code %d using control down', keyCode)
  )
  if not ok then
    hs.alert.show("Space switch failed")
    print("Space switch failed: " .. tostring(result))
  end
end

local function keyboardReadyForSpaceSwitch()
  local modifiers = hs.eventtap.checkKeyboardModifiers()
  return not modifiers.ctrl and not modifiers.alt and not modifiers.shift and not modifiers.cmd
end

local function runSpaceSwitchWhenReady(direction, screen, attempts)
  if attempts > 12 then
    hs.alert.show("Release modifiers to switch Space")
    return
  end

  if not keyboardReadyForSpaceSwitch() then
    spaceSwitchTimer = hs.timer.doAfter(0.03, function()
      runSpaceSwitchWhenReady(direction, screen, attempts + 1)
    end)
    return
  end

  runNativeSpaceSwitch(direction, screen)
end

local function queueSpaceSwitch(direction)
  local screen = currentScreen()
  if not screen then
    return
  end

  moveMouseToScreen(screen)

  if spaceSwitchTimer then
    spaceSwitchTimer:stop()
    spaceSwitchTimer = nil
  end

  runSpaceSwitchWhenReady(direction, screen, 0)
end

_G.windowFocusCallback = function(window)
  rememberFocusedWindow(window)
end
_G.windowFocusWatcher = hs.window.filter.default:subscribe(hs.window.filter.windowFocused, _G.windowFocusCallback)
rememberFocusedWindow()

hs.hotkey.bind(focusKeys, "j", function()
  cycleWindowOnCurrentScreen(1)
end)

hs.hotkey.bind(focusKeys, "k", function()
  cycleWindowOnCurrentScreen(-1)
end)

hs.hotkey.bind(focusKeys, "h", function()
  focusLastWindowOnScreen(screenInDirection("left"))
end)

hs.hotkey.bind(focusKeys, "l", function()
  focusLastWindowOnScreen(screenInDirection("right"))
end)

hs.hotkey.bind(spaceKeys, "h", function()
  queueSpaceSwitch("left")
end)

hs.hotkey.bind(spaceKeys, "l", function()
  queueSpaceSwitch("right")
end)

hs.alert.show("Window and Space keys loaded")
