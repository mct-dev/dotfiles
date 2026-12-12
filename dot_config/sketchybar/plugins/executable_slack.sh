#!/opt/homebrew/bin/bash
# Slack unread badge, quietly. Numbers only (DMs/mentions), never the plain "•". Hidden during a focus block.
source "$HOME/.config/sketchybar/lib.sh"

badge=$(lsappinfo info -only StatusLabel "Slack" 2>/dev/null | sed -n 's/.*"label"="\([0-9][0-9]*\)".*/\1/p')
if [[ -z "$badge" ]] || focus_active; then
  sketchybar --set slack drawing=off
else
  sketchybar --set slack drawing=on label="$badge"
fi
