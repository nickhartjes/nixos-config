#!/usr/bin/env bash
# Runs filter.jq over filter-cases/: each NAME.in.json with a NAME.out.json must
# give that output; one without must make jq fail.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
allow="${1:?allowlist JSON}"
fail=0
for input in "$here"/filter-cases/*.in.json; do
  name="$(basename "$input" .in.json)"
  expected="$here/filter-cases/$name.out.json"
  if [ -e "$expected" ]; then
    if diff <(jq -S . "$expected") <(jq -S --argjson allow "$allow" -f "$here/filter.jq" "$input"); then
      echo "ok   $name"
    else
      echo "FAIL $name: output differs"; fail=1
    fi
  elif jq --argjson allow "$allow" -f "$here/filter.jq" "$input" >/dev/null 2>&1; then
    echo "FAIL $name: accepted a bad document"; fail=1
  else
    echo "ok   $name (rejected)"
  fi
done
exit "$fail"
