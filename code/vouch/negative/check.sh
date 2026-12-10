#!/usr/bin/env bash
# Negative controls for the axiom gate: every file here MUST fail to compile, and must fail
# because the gate rejected it. Run from code/vouch after `lake build`.
set -uo pipefail
cd "$(dirname "$0")/.."
status=0
for f in negative/*.lean; do
  out="$(lake env lean "$f" 2>&1)"
  code=$?
  if [ "$code" -eq 0 ]; then
    echo "FAIL: $f compiled, so the gate is asleep"
    status=1
  elif ! grep -q "gate failed for" <<<"$out"; then
    echo "FAIL: $f failed for a reason other than the gate:"
    echo "$out"
    status=1
  else
    echo "ok: $f rejected by the gate"
  fi
done
exit "$status"
