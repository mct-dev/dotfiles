#!/opt/homebrew/bin/bash
# The one thing allowed to break focus.
#
# Critical = an unacknowledged, accepted (live, past triage) incident that is new (created in the last 12h) or
# SEV0/SEV1, or any file dropped into ~/.local/state/sketchybar/alerts/
# (one line: "text|url"). Anything can raise an alert that way: a mail watcher,
# a cron job, a script. New criticals turn the pill red, chime once and post a
# notification. Click the pill to see them; click one to open it and clear it.
#
# Also owns the on-call pill. Data comes from hq's caches; this refreshes them
# (incidents + on-call only, no LLM cost) when they're older than ~a minute.
source "$HOME/.config/sketchybar/lib.sh"

INC="$HQ_DIR/cache/incidents.json"
ONC="$HQ_DIR/cache/oncall.json"
SEEN="$STATE_DIR/seen"
NOTIFIED="$STATE_DIR/notified"
SIG="$STATE_DIR/popup.sig"
touch "$SEEN" "$NOTIFIED"

sync_caches() {
  [[ -x "$HQ_BIN" ]] || return
  (( $(cache_age incidents) < 50 )) && return
  local lock="$STATE_DIR/sync.lock"
  if ! mkdir "$lock" 2>/dev/null; then
    # A crashed run can leave the lock behind; drop it after two minutes.
    (( $(now) - $(stat -f %m "$lock" 2>/dev/null || echo 0) > 120 )) && rm -rf "$lock"
    return
  fi
  perl -e 'alarm 25; exec @ARGV' /bin/zsh -c \
    'source ~/.zshrc_env_vars 2>/dev/null; ~/.local/bin/hq sync incidents oncall' >/dev/null 2>&1
  rm -rf "$lock"
}

# Prints "key<TAB>text<TAB>url" for every unacknowledged critical.
criticals() {
  if [[ -f "$INC" ]]; then
    jq -r --argjson now "$(now)" '
      .data[]?
      | select(.cat == "live")
      | (.created | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601) as $c
      | select(($now - $c) < 43200 or ((.sev // "") | test("^(SEV ?[01]|P[01]|Critical)$"; "i")))
      | ["inc:" + .ref, (.ref + (if (.sev // "") != "" then " " + .sev else "" end) + " · " + .name), .url]
      | @tsv' "$INC" 2>/dev/null | while IFS=$'\t' read -r key text url; do
        grep -qxF "$key" "$SEEN" || printf '%s\t%s\t%s\n' "$key" "$text" "$url"
      done
  fi
  local f line
  for f in "$STATE_DIR"/alerts/*; do
    [[ -f "$f" ]] || continue
    IFS= read -r line < "$f" || [[ -n "$line" ]] || continue
    printf 'file:%s\t%s\t%s\n' "$(basename "$f")" "${line%%|*}" "$( [[ "$line" == *"|"* ]] && echo "${line#*|}" )"
  done
}

ack() { # key
  case "$1" in
    file:*) rm -f "$STATE_DIR/alerts/${1#file:}" ;;
    *) grep -qxF "$1" "$SEEN" || echo "$1" >> "$SEEN" ;;
  esac
}

render_oncall() {
  local mine open
  mine=$(jq -r '[.data[]? | select(.me)] | first | .schedule // empty' "$ONC" 2>/dev/null)
  open=$(jq -r '[.data[]? | select(.cat == "live")] | length' "$INC" 2>/dev/null); open=${open:-0}
  if [[ -n "$mine" ]]; then
    sketchybar --set oncall drawing=on icon.color=$CYAN \
      label="on call$( ((open > 0)) && echo " · $open open" )" label.color=$FG_DIM
  elif (( open > 0 )); then
    sketchybar --set oncall drawing=on icon.color=$FG_FAINT label="$open open" label.color=$FG_FAINT
  else
    sketchybar --set oncall drawing=off
  fi
}

render() {
  local list n first text sig
  list=$(criticals)
  n=$(grep -c . <<<"$list")

  if (( n == 0 )); then
    sketchybar --remove '/critical\.item\..*/' >/dev/null 2>&1; rm -f "$SIG"
    if [[ -x "$HQ_BIN" ]] && (( $(cache_age incidents) > 600 )); then
      sketchybar --set critical drawing=on popup.drawing=off icon="$ICON_ALERT" icon.color=$YELLOW \
        label="incidents unknown" label.color=$FG_FAINT background.drawing=off \
        click_script="$PLUGIN_DIR/alerts.sh sync"
    else
      sketchybar --set critical drawing=off popup.drawing=off
    fi
    return
  fi

  IFS=$'\t' read -r _ first _ <<<"$(head -1 <<<"$list")"
  text=$(truncate_text "$first" 42)
  (( n > 1 )) && text="$text  +$((n - 1))"
  sketchybar --set critical drawing=on icon="$ICON_FIRE" icon.color=$ON_RED label="$text" \
    label.color=$ON_RED background.drawing=on background.color=$RED \
    click_script="sketchybar --set critical popup.drawing=toggle"

  # Rebuild the popup only when the set of alerts changes.
  sig=$(cut -f1 <<<"$list" | shasum | cut -c1-12)
  have=$(sketchybar --query critical | jq -r ".popup.items // [] | length")
  if [[ "$sig" != "$(cat "$SIG" 2>/dev/null)" || "$have" == "0" ]]; then
    local args=() i=0 key t url
    sketchybar --remove '/critical\.item\..*/' >/dev/null 2>&1
    while IFS=$'\t' read -r key t url; do
      i=$((i + 1))
      args+=(--add item "critical.item.$i" popup.critical --set "critical.item.$i"
             icon="$ICON_FIRE" icon.color=$RED icon.padding_left=10 label="$(truncate_text "$t" 70)"
             label.color=$FG label.padding_right=14 click_script="$PLUGIN_DIR/alerts.sh open '$key'")
    done <<<"$list"
    args+=(--add item critical.item.ack popup.critical --set critical.item.ack icon="$ICON_DONE"
           icon.color=$FG_FAINT icon.padding_left=10 label="Mark all seen" label.color=$FG_DIM
           click_script="$PLUGIN_DIR/alerts.sh ackall")
    sketchybar "${args[@]}"
    echo "$sig" > "$SIG"
  fi

  # Chime once per new critical, never again for the same one.
  local fresh=() k
  while IFS=$'\t' read -r k t _; do
    grep -qxF "$k" "$NOTIFIED" || { fresh+=("$t"); echo "$k" >> "$NOTIFIED"; }
  done <<<"$list"
  if (( ${#fresh[@]} > 0 )); then
    afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1 &
    osascript -e "display notification \"${fresh[0]//\"/\'}\" with title \"Critical\"" >/dev/null 2>&1 &
    sketchybar --animate sin 12 --set critical y_offset=5 y_offset=0 y_offset=3 y_offset=0
  fi
}

case "$1" in
  open)
    url=$(criticals | awk -F'\t' -v k="$2" '$1 == k { print $3; exit }')
    ack "$2"; sketchybar --set critical popup.drawing=off
    [[ -n "$url" ]] && open "$url"
    render; exit 0 ;;
  ackall)
    criticals | cut -f1 | while read -r k; do ack "$k"; done
    sketchybar --set critical popup.drawing=off; render; render_oncall; exit 0 ;;
  sync)
    sync_caches; render; render_oncall; exit 0 ;;
esac

if [[ "$SENDER" == "mouse.exited.global" ]]; then
  sketchybar --set critical popup.drawing=off; exit 0
fi
sync_caches
render
render_oncall
