#!/usr/bin/env bash
set -euo pipefail
api=${TUNARR_API:-http://127.0.0.1:$TUNARR_PORT/api}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

get() {
  curl -fsS "$api/$1"
}

send() {
  curl -fsS -X "$1" "$api/$2" -H 'Content-Type: application/json' --data-binary "@$3"
}

refill() {
  local show=$1 source=$2 library id offset=0
  library=$(get media-sources | jq -er --arg n "$source" '.[] | select(.name == $n) | .libraries[0].id')
  id=$(get custom-shows | jq -er --arg n "$show" '.[] | select(.name == $n) | .id')
  : >"$work/programs"
  while get "media-libraries/$library/programs?limit=1000&offset=$offset" >"$work/page"; do
    jq -c '.result[] | select(.program.state == "ok") | {type: "content", duration, id}' "$work/page" >>"$work/programs"
    (( $(jq '.result | length' "$work/page") == 1000 )) || break
    offset=$(( offset + 1000 ))
  done
  jq -s --arg n "$show" '{name: $n, enableSync: false, programs: .}' "$work/programs" >"$work/show"
  send PUT "custom-shows/$id" "$work/show" >/dev/null
  echo "$show: $(wc -l <"$work/programs") programs"
}

regenerate() {
  local number=$1 id preview
  id=$(get channels | jq -er --argjson n "$number" '.[] | select(.number == $n) | .id')
  get "channels/$id/schedule" >"$work/schedule"
  case $(jq -r .schedule.type "$work/schedule") in
    random) preview=schedule-slots ;;
    time) preview=schedule-time-slots ;;
    *) echo "channel $number: no slot schedule" >&2; return 1 ;;
  esac
  send POST "channels/$id/$preview" "$work/schedule" >"$work/preview"
  jq --slurpfile s "$work/schedule" '{
    type: $s[0].schedule.type,
    schedule: $s[0].schedule,
    programs: (.programs | keys),
    seed,
    discardCount
  }' "$work/preview" >"$work/programming"
  send POST "channels/$id/programming" "$work/programming" >/dev/null
  echo "channel $number: regenerated"
}

# Custom shows rebuilt from a whole local library: show name, source name.
refill 'WSG2 YouTube' YouTube

for number in 1 2; do
  regenerate "$number"
done
