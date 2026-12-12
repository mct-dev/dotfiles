#!/opt/homebrew/bin/bash
# Reloads the bar when a notched screen appears or goes away (docking the
# laptop, closing the lid), so height and the focus position stay right.
source "$HOME/.config/sketchybar/lib.sh"
[[ "$(notch_geometry)" == "$(sketchybar --query displays_watch | jq -r '.label.value')" ]] || sketchybar --reload
