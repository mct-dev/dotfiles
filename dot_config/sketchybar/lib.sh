# Shared by sketchybarrc and every plugin. Plugins don't inherit sketchybarrc's
# environment, so everything they need is set here.

export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
CONFIG_DIR="$HOME/.config/sketchybar"
PLUGIN_DIR="$CONFIG_DIR/plugins"
STATE_DIR="$HOME/.local/state/sketchybar"   # seen/acked alerts, drop-in alerts
HQ_DIR="$HOME/.local/state/hq"              # focus block, goals, caches (owned by hq)
HQ_BIN="$HOME/.local/bin/hq"                 # work machine only; incident/on-call items stay hidden without it
mkdir -p "$STATE_DIR/alerts"

# Colors come from the active mac-theme (Raycast picker). mac-theme.py rewrites
# this file and reloads the bar on every theme switch.
COLORS_FILE="$HOME/.config/mac-themes/sketchybar-colors.sh"
if [[ ! -f "$COLORS_FILE" ]]; then
  python3 "$HOME/.config/mac-themes/bin/mac-theme.py" sketchybar >/dev/null 2>&1
fi
# Fallback: Deep Woods.
BAR_COLOR=0xb80f1c13 BAR_BORDER=0x38a0cd84 POPUP_COLOR=0xf00f1c13 POPUP_BORDER=0x55a0cd84
FG=0xffd5e2d8 FG_DIM=0xffadc2b3 FG_FAINT=0xff68756c ACCENT=0xffa0cd84 ON_ACCENT=0xff0f1c13
PILL=0xcc172b1d PILL_HI=0xe6274931 RED=0xffd2887f ON_RED=0xff0f1c13 YELLOW=0xffd2c17f
GREEN=0xff7fd287 CYAN=0xff7fd2c4 SHADOW=0x66000000 TRANSPARENT=0x00000000
[[ -f "$COLORS_FILE" ]] && source "$COLORS_FILE"

# Machine-only settings (not in dotfiles): e.g. INCIDENTS_URL for the on-call pill.
INCIDENTS_URL=""
[[ -f "$CONFIG_DIR/local.sh" ]] && source "$CONFIG_DIR/local.sh"

TEXT_FONT="SF Pro Rounded"
ICON_FONT="Hack Nerd Font"
APP_FONT="sketchybar-app-font"

ICON_LEAF=$'\U000F032A'
ICON_FOCUS=$'\U000F04FE'
ICON_GOAL=$'\U000F08C9'
ICON_DONE=$'\U000F012C'
ICON_FIRE=$'\U000F0238'
ICON_ALERT=$'\U000F0026'
ICON_ONCALL=$'\U000F087E'
ICON_MEETING=$'\U000F00F0'
ICON_VIDEO=$'\U000F0567'
ICON_PARKED=$'\U000F0E66'

now() { date +%s; }

# True while an hq focus block is running (`hq focus "label" 50`).
focus_active() {
  jq -e --argjson now "$(now)" '.until > $now' "$HQ_DIR/focus.json" >/dev/null 2>&1
}

# Seconds since an hq cache file was written; huge if missing.
cache_age() {
  local ts
  ts=$(jq -r '.ts // 0' "$HQ_DIR/cache/$1.json" 2>/dev/null) || ts=0
  echo $(( $(now) - ${ts%.*} ))
}

truncate_text() { # text max
  local t="$1" n="$2"
  if (( ${#t} > n )); then printf '%s…' "${t:0:n-1}"; else printf '%s' "$t"; fi
}

# ── notch ───────────────────────────────────────────────────────────────
# The bar is as tall as the notch and sits flush at the top, so on a notched
# screen the notch itself splits it in two. Screens without one get the same
# height (the fallback is a MacBook Air/Pro notch).
NOTCH_HEIGHT_FALLBACK=32
NOTCH_TOP_GAP=5   # px of breathing room above the bar on notched screens
NOTCH_SIDE_GAP=12  # px between the screen edges and the bar sections on notched screens
NOTCH_GAP=10   # breathing room between the notch and the items beside it

# Prints "<height> <width>" for the first notched screen, or nothing.
notch_geometry() {
  [[ -n "$NOTCH_FAKE" ]] && { echo "$NOTCH_FAKE"; return; }   # testing: NOTCH_FAKE="37 190"
  osascript -l JavaScript -e '
    ObjC.import("AppKit");
    var s = $.NSScreen.screens, out = "";
    for (var i = 0; i < s.count; i++) {
      var sc = s.objectAtIndex(i), top = sc.safeAreaInsets.top;
      if (top > 0) {
        var w = sc.frame.size.width - sc.auxiliaryTopLeftArea.size.width - sc.auxiliaryTopRightArea.size.width;
        out = Math.round(top) + " " + Math.round(w); break;
      }
    }
    out' 2>/dev/null
}
