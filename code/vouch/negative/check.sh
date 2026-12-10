#!/usr/bin/env bash
# Negative controls. Run from code/vouch after `lake build`.
# For the axiom gate: every negative/*.lean file MUST fail to compile, and must fail because
# the gate rejected it.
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

# Negative controls for the theorems themselves: each patch under negative/mutants/ plants a
# bug in a copy of the co-signer's wire handler, and the proofs in VouchCore/WireProofs.lean
# MUST then fail to compile, inside the safety proofs. The untouched copy must compile, so a
# rejection can only come from the planted bug.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
single_file() { # <Wire.lean> <output>: the handler and its proofs as one stand-alone module
  { echo "import VouchCore.Proofs"
    grep -v '^import ' "$1"
    grep -v '^import ' VouchCore/WireProofs.lean
  } > "$2"
}
single_file VouchCore/Wire.lean "$work/Unmutated.lean"
if ! out="$(lake env lean "$work/Unmutated.lean" 2>&1)"; then
  echo "FAIL: the unmutated wire handler and proofs do not compile stand-alone:"
  echo "$out"
  status=1
fi
for p in negative/mutants/*.patch; do
  cp VouchCore/Wire.lean "$work/Wire.lean"
  if ! patch -s -F0 "$work/Wire.lean" < "$p" || cmp -s VouchCore/Wire.lean "$work/Wire.lean"; then
    echo "FAIL: $p no longer applies to VouchCore/Wire.lean, so it controls nothing"
    status=1
    continue
  fi
  single_file "$work/Wire.lean" "$work/Mutant.lean"
  first="$(grep -n '^/-! ## What leaves the co-signer' "$work/Mutant.lean" | head -1 | cut -d: -f1)"
  out="$(lake env lean "$work/Mutant.lean" 2>&1)"
  code=$?
  errs="$(grep -E '^[^ ]*Mutant\.lean:[0-9]+:[0-9]+: error' <<<"$out" | sed -E 's/^[^ ]*Mutant\.lean:([0-9]+):.*/\1/')"
  if [ "$code" -eq 0 ]; then
    echo "FAIL: $p compiled, so the wire safety theorems do not notice the planted bug"
    status=1
  elif [ -z "$first" ] || [ -z "$errs" ] || [ "$(sort -n <<<"$errs" | head -1)" -lt "$first" ]; then
    echo "FAIL: $p failed for a reason other than the wire safety proofs:"
    echo "$out"
    status=1
  else
    echo "ok: $p rejected by the wire safety proofs ($(wc -l <<<"$errs" | tr -d ' ') errors, all inside them)"
  fi
done
exit "$status"
