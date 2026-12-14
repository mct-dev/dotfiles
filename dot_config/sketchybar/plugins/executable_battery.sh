#!/opt/homebrew/bin/bash
source "$HOME/.config/sketchybar/lib.sh"

power=$(pmset -g batt)
if [[ ! $power =~ InternalBattery[^%]*[[:space:]]([0-9]+)% ]]; then
  sketchybar --set battery drawing=off
  exit 0
fi
percent=${BASH_REMATCH[1]}
color=$FG_DIM
if [[ $power == *"AC Power"* ]]; then
  icon=$'\U000F0084' # battery charging
  color=$GREEN
elif (( percent >= 90 )); then icon=
elif (( percent >= 65 )); then icon=
elif (( percent >= 40 )); then icon=
elif (( percent >= 20 )); then icon=
else icon=; color=$RED
fi
sketchybar --set battery drawing=on icon="$icon" icon.color="$color" label="$percent%"
