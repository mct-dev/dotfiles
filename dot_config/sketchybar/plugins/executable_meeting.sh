#!/opt/homebrew/bin/bash
# Next meeting within the hour, from hq's calendar cache (only if it's today's).
# hq refreshes that cache itself (`hq sync calendar`); the bar never pays for it.
source "$HOME/.config/sketchybar/lib.sh"

cal="$HQ_DIR/cache/calendar.json"
hide() { sketchybar --set meeting drawing=off; exit 0; }
[[ -f "$cal" ]] || hide
[[ "$(jq -r '.data.day // ""' "$cal")" == "$(date +%Y-%m-%d)" ]] || hide

next=$(jq -r --argjson now "$(now)" '
  def ts: (.[0:19] + "Z" | fromdateiso8601)
          - ((.[19:20] + "1" | tonumber) * ((.[20:22] | tonumber) * 3600 + (.[23:25] | tonumber) * 60));
  [ .data.events[]
    | select(.all_day | not) | select(.self_status != "declined")
    | . + {s: (.start | ts), e: (.end | ts)}
    | select(.e > $now and .s - $now <= 3600 and $now - .s <= 300) ]
  | sort_by(.s) | first // empty
  | [(.s - $now | floor), .summary, (.join // .link // "")] | @tsv' "$cal" 2>/dev/null)
[[ -n "$next" ]] || hide
IFS=$'\t' read -r secs title url <<<"$next"
mins=$(( (secs + 59) / 60 ))

if focus_active && (( mins > 10 )); then hide; fi

title=$(truncate_text "$title" 28)
if (( secs <= 0 )); then
  sketchybar --set meeting drawing=on icon="$ICON_VIDEO" icon.color=$ON_ACCENT label="now · $title" \
    label.color=$ON_ACCENT background.drawing=on background.color=$ACCENT click_script="open '$url'"
elif (( mins <= 5 )); then
  sketchybar --set meeting drawing=on icon="$ICON_MEETING" icon.color=$YELLOW label="$title · ${mins}m" \
    label.color=$FG background.drawing=on background.color=$PILL_HI click_script="open '$url'"
else
  sketchybar --set meeting drawing=on icon="$ICON_MEETING" icon.color=$FG_FAINT label="$title · ${mins}m" \
    label.color=$FG_DIM background.drawing=off click_script="open '$url'"
fi
