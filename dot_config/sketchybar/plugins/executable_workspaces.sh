#!/opt/homebrew/bin/bash
# AeroSpace workspaces: show the focused one plus any with windows. Hidden if AeroSpace isn't running.
source "$HOME/.config/sketchybar/lib.sh"

focused=$(aerospace list-workspaces --focused 2>/dev/null)
if [[ -z "$focused" ]]; then
  args=(); for i in {1..9}; do args+=(--set ws.$i drawing=off); done
  sketchybar "${args[@]}"; exit 0
fi
[[ -n "$FOCUSED_WORKSPACE" ]] && focused="$FOCUSED_WORKSPACE"
occupied=$(aerospace list-workspaces --monitor all --empty no 2>/dev/null)

args=(--animate tanh 8)
for i in {1..9}; do
  if [[ "$i" == "$focused" ]]; then
    args+=(--set ws.$i drawing=on background.drawing=on background.color=$ACCENT label.color=$ON_ACCENT)
  elif grep -qx "$i" <<<"$occupied"; then
    args+=(--set ws.$i drawing=on background.drawing=on background.color=$PILL label.color=$FG_DIM)
  else
    args+=(--set ws.$i drawing=off)
  fi
done
sketchybar "${args[@]}"
