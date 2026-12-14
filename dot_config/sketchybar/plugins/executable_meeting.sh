#!/opt/homebrew/bin/bash
source "$HOME/.config/sketchybar/lib.sh"

if [[ $SENDER == mouse.exited.global ]]; then
  sketchybar --set meeting popup.drawing=off
  exit 0
fi

export STATE_DIR PLUGIN_DIR TEXT_FONT ACCENT FG FG_DIM FG_FAINT YELLOW PILL_HI
export ICON_MEETING ICON_VIDEO ICON_DONE SKETCHYBAR_CALENDAR_ACCOUNT
exec python3 "$CONFIG_DIR/helpers/next_event.py" "$@"
