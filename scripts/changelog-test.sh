#!/usr/bin/env bash
# Every root changelog-*.json has at most 12 entries a date, each at most 80
# characters.
set -euo pipefail
cd "$(dirname "$0")/.."
status=0
for f in changelog-*.json; do
    out="$(jq --raw-output --arg f "$f" '.[] | .date as $d
        | (select((.changes | length) > 12) | "\($f) \($d): \(.changes | length) entries, over 12"),
          (.changes[] | select(length > 80) | "\($f) \($d): \(length) characters, over 80: \(.)")' "$f")"
    if [ -n "$out" ]; then echo "$out" >&2; status=1; fi
done
[ "$status" -eq 0 ] && echo ok
exit "$status"
