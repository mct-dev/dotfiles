#!/opt/homebrew/bin/bash
source "$HOME/.config/sketchybar/lib.sh"
sketchybar --set clock label="$(date '+%a %b %-d   %-I:%M')"
