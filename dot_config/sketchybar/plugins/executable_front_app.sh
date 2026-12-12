#!/opt/homebrew/bin/bash
source "$HOME/.config/sketchybar/lib.sh"
source "$CONFIG_DIR/helpers/icon_map.sh"

app="$INFO"
if [[ -z "$app" ]]; then
  app=$(lsappinfo info -only name "$(lsappinfo front)" 2>/dev/null | sed -n 's/.*"="\(.*\)"$/\1/p')
fi
[[ -z "$app" ]] && exit 0
__icon_map "$app"
sketchybar --set front_app icon="$icon_result" label="$app"
