# One round of the watch on homelab-5900x-01 (ci-host-alert.nix): run every 5 minutes.
# Offline for LIMIT_S or longer: one Slack message. Back after that: one more. A restart
# or a short break says nothing. A message Slack did not take is tried again next round.
set -euo pipefail

since="$STATE_DIRECTORY/offline-since"
told="$STATE_DIRECTORY/told"
now=$(date +%s)

say() {
  payload=$(jq -n --arg text "$1" '{text: $text}')
  # Keep the webhook out of argv and the journal.
  printf 'url = "%s"\n' "$(cat "$CREDENTIALS_DIRECTORY/webhook")" |
    curl --config - --fail --silent --show-error --retry 3 --max-time 30 \
      -H 'Content-Type: application/json' --data "$payload"
}

reachable() {
  for port in $PORTS; do
    if nc -z -w 5 "$HOST" "$port" 2>/dev/null; then return 0; fi
  done
  return 1
}

if reachable; then
  if [ -e "$told" ]; then
    say "$HOST is back online after $(((now - $(cat "$since")) / 60)) minutes. Waiting CI jobs start by themselves."
  fi
  rm -f "$told" "$since"
  exit 0
fi

if [ ! -s "$since" ]; then echo "$now" >"$since"; fi
offline=$((now - $(cat "$since")))
echo "$HOST is not reachable, $offline s so far"
if [ "$offline" -ge "$LIMIT_S" ] && [ ! -e "$told" ]; then
  say "$HOST has been offline for $((offline / 60)) minutes: no CI job runs until it is back. Is it switched on and connected?"
  touch "$told"
fi
