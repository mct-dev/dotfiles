#!/opt/homebrew/bin/bash
# Center pill: the current focus block, or your #1 priority when there isn't one.
# Click: your priorities; pick one to start a 50-minute block.
# Shares hq's focus file, so `hq focus ...` and the bar stay in sync.
source "$HOME/.config/sketchybar/lib.sh"

FOCUS="$HQ_DIR/focus.json"
GOALS="$HQ_DIR/goals.json"
BLOCK_MIN=50

open_goals() { jq -r '[.[] | select(.status == "open")] | .[] | [.id, .text, (.okr // "")] | @tsv' "$GOALS" 2>/dev/null; }

changed() { sketchybar --trigger hq_focus_change; }

start_block() { # goal index (1-based)
  local line id text t
  line=$(open_goals | sed -n "${1}p"); [[ -z "$line" ]] && return
  IFS=$'\t' read -r id text _ <<<"$line"
  t=$(now)
  jq -n --arg label "$text" --arg goal "$id" --argjson s "$t" --argjson u $((t + BLOCK_MIN * 60)) \
    '{label: $label, start: $s, until: $u, goal: $goal}' > "$FOCUS"
}

popup_item() { # name, then --set args
  local name="$1"; shift
  args+=(--add item "focus.p.$name" popup.focus --set "focus.p.$name" "$@")
}

build_popup() {
  sketchybar --remove '/focus\.p\..*/' >/dev/null 2>&1
  args=()
  popup_item head icon.drawing=off label="PRIORITIES" label.color=$FG_FAINT \
    label.font="$TEXT_FONT:Bold:11.0" label.padding_left=10 background.drawing=off
  local i=0 id text okr
  while IFS=$'\t' read -r id text okr; do
    i=$((i + 1))
    popup_item "g$i" icon="$i" icon.font="$TEXT_FONT:Bold:13.0" icon.color=$ACCENT icon.padding_left=10 \
      label="$text" label.color=$FG label.padding_right=14 background.drawing=off \
      click_script="$PLUGIN_DIR/focus.sh start $i"
  done < <(open_goals)
  (( i == 0 )) && popup_item none icon.drawing=off label="No open goals in hq" label.color=$FG_DIM label.padding_left=10

  if focus_active; then
    popup_item extend icon="+" icon.color=$FG_DIM icon.padding_left=10 label="10 more minutes" \
      label.color=$FG_DIM click_script="$PLUGIN_DIR/focus.sh extend"
    popup_item stop icon="$ICON_DONE" icon.color=$GREEN icon.padding_left=10 label="End block" \
      label.color=$FG_DIM click_script="$PLUGIN_DIR/focus.sh stop"
  else
    popup_item hint icon.drawing=off label="Click one to start a ${BLOCK_MIN}m block. Slack hides until it ends." \
      label.color=$FG_FAINT label.font="$TEXT_FONT:Medium:12.0" label.padding_left=10 label.padding_right=14
  fi

  local parked
  parked=$(grep -c "^- $(date +%Y-%m-%d)" "$HQ_DIR/parked.md" 2>/dev/null)
  if (( parked > 0 )); then
    popup_item parked icon="$ICON_PARKED" icon.color=$FG_FAINT icon.padding_left=10 \
      label="$parked parked thought$( ((parked > 1)) && echo s ) today" label.color=$FG_FAINT
  fi
  sketchybar "${args[@]}" --set focus popup.drawing=toggle
}

render() {
  local label until left
  if focus_active; then
    label=$(jq -r '.label // "Focus"' "$FOCUS"); until=$(jq -r '.until | floor' "$FOCUS")
    left=$(( (until - $(now) + 59) / 60 ))
    sketchybar --animate tanh 10 --set focus icon="$ICON_FOCUS" icon.color=$ACCENT \
      label="$(truncate_text "$label" 44)  ·  ${left}m" label.color=$FG \
      background.drawing=on background.color=$PILL_HI
    return
  fi
  until=$(jq -r '.until // 0 | floor' "$FOCUS" 2>/dev/null)
  if [[ -n "$until" ]] && (( until > 0 && $(now) - until < 300 )); then
    sketchybar --set focus icon="$ICON_DONE" icon.color=$GREEN label="Block done. Breathe." \
      label.color=$FG_DIM background.drawing=on background.color=$PILL
    return
  fi
  label=$(open_goals | head -1 | cut -f2)
  sketchybar --animate tanh 10 --set focus icon="$ICON_GOAL" icon.color=$FG_FAINT \
    label="${label:-Pick a priority}" label.color=$FG_DIM background.drawing=off
}

case "$1" in
  click) build_popup; exit 0 ;;
  start) start_block "$2"; sketchybar --set focus popup.drawing=off; changed; exit 0 ;;
  extend) [[ -f "$FOCUS" ]] && jq '.until += 600' "$FOCUS" > "$FOCUS.tmp" && mv "$FOCUS.tmp" "$FOCUS"
          sketchybar --set focus popup.drawing=off; changed; exit 0 ;;
  stop) rm -f "$FOCUS"; sketchybar --set focus popup.drawing=off; changed; exit 0 ;;
esac

if [[ "$SENDER" == "mouse.exited.global" ]]; then
  sketchybar --set focus popup.drawing=off; exit 0
fi
render
