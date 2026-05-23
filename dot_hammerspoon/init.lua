local focusKeys = { "ctrl", "alt" }
local cycleTimeoutSeconds = 1.25
local cycleFocusDelaySeconds = 0.015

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

if _G.windowFocusWatcher then
  _G.windowFocusWatcher = nil
end

if _G.windowHotkeys then
  for _, hotkey in ipairs(_G.windowHotkeys) do
    pcall(function()
      hotkey:delete()
    end)
  end
end
_G.windowHotkeys = {}

local cycleState = {
  screenId = nil,
  entries = nil,
  index = nil,
  expiresAt = 0,
  focusTimer = nil,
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

local function appKeyForWindow(window)
  local app = protectedCall(function()
    return window:application()
  end)
  if app then
    local pid = protectedCall(function()
      return app:pid()
    end)
    if pid then
      return "pid:" .. tostring(pid)
    end
  end

  local id = protectedCall(function()
    return window:id()
  end)
  if id then
    return "window:" .. tostring(id)
  end

  return nil
end

local function appEntriesOnScreen(screen)
  local entries = {}
  local seen = {}
  if not screen then
    return entries
  end

  local screenId = screen:id()
  for _, window in ipairs(hs.window.orderedWindows()) do
    if windowIsUsable(window) then
      local windowScreen = window:screen()
      local appKey = appKeyForWindow(window)
      if windowScreen and windowScreen:id() == screenId and appKey and not seen[appKey] then
        seen[appKey] = true
        table.insert(entries, {
          window = window,
          appKey = appKey,
        })
      end
    end
  end

  return entries
end

local function findAppIndex(entries, targetAppKey)
  if not targetAppKey then
    return nil
  end

  for index, entry in ipairs(entries) do
    if entry.appKey == targetAppKey then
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

local function resetCycle()
  if cycleState.focusTimer then
    cycleState.focusTimer:stop()
  end

  cycleState.screenId = nil
  cycleState.entries = nil
  cycleState.index = nil
  cycleState.expiresAt = 0
  cycleState.focusTimer = nil
end

local function scheduleCycleFocus()
  if cycleState.focusTimer then
    cycleState.focusTimer:stop()
    cycleState.focusTimer = nil
  end

  cycleState.focusTimer = hs.timer.doAfter(cycleFocusDelaySeconds, function()
    cycleState.focusTimer = nil

    local entries = cycleState.entries
    local index = cycleState.index
    local entry = entries and index and entries[index] or nil
    if not entry then
      resetCycle()
      return
    end

    local focused = protectedCall(function()
      entry.window:focus()
      return true
    end)
    if not focused then
      resetCycle()
    end
  end)
end

local function cycleAppOnCurrentScreen(step)
  local now = hs.timer.secondsSinceEpoch()
  local entries = nil
  local currentIndex = nil
  local screenId = nil

  if cycleState.entries and now < cycleState.expiresAt then
    screenId = cycleState.screenId
    entries = cycleState.entries
    currentIndex = cycleState.index or 1
  end

  if not entries or #entries == 0 then
    if cycleState.focusTimer then
      cycleState.focusTimer:stop()
      cycleState.focusTimer = nil
    end

    local screen = currentScreen()
    if not screen then
      return
    end

    screenId = screen:id()
    entries = appEntriesOnScreen(screen)
    local focused = hs.window.focusedWindow()
    local focusedAppKey = focused and appKeyForWindow(focused) or nil
    currentIndex = findAppIndex(entries, focusedAppKey) or 1
  end

  if #entries == 0 then
    return
  end

  local targetIndex = ((currentIndex - 1 + step) % #entries) + 1

  cycleState.screenId = screenId
  cycleState.entries = entries
  cycleState.index = targetIndex
  cycleState.expiresAt = now + cycleTimeoutSeconds

  scheduleCycleFocus()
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

  local windows = windowsOnScreen(screen)
  if #windows > 0 and focusWindow(windows[1]) then
    moveMouseToWindow(windows[1])
    resetCycle()
    return
  end

  moveMouseToScreen(screen)
  hs.alert.show("No focusable window on target monitor")
end

local function bindHotkey(modifiers, key, fn)
  local hotkey = hs.hotkey.bind(modifiers, key, fn)
  if hotkey then
    table.insert(_G.windowHotkeys, hotkey)
  end
end

bindHotkey(focusKeys, "j", function()
  cycleAppOnCurrentScreen(1)
end)

bindHotkey(focusKeys, "k", function()
  cycleAppOnCurrentScreen(-1)
end)

bindHotkey(focusKeys, "h", function()
  focusLastWindowOnScreen(screenInDirection("left"))
end)

bindHotkey(focusKeys, "l", function()
  focusLastWindowOnScreen(screenInDirection("right"))
end)

hs.alert.show("Window keys loaded")
