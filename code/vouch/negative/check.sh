#!/usr/bin/env bash
# Negative controls. Run from code/vouch after `lake build`.
# For the axiom gate: every negative/*.lean file MUST fail to compile, must fail because the
# gate rejected it, and the gate's message must contain every `-- expect:` line of the file.
set -uo pipefail
cd "$(dirname "$0")/.."
status=0
for f in negative/*.lean; do
  out="$(lake env lean "$f" 2>&1)"
  code=$?
  expects="$(sed -n 's/^-- expect: //p' "$f")"
  missing=""
  while IFS= read -r want; do
    [ -z "$want" ] || grep -qF -- "$want" <<<"$out" || missing="$want"
  done <<<"$expects"
  if [ "$code" -eq 0 ]; then
    echo "FAIL: $f compiled, so the gate is asleep"
    status=1
  elif ! grep -q "gate failed for" <<<"$out"; then
    echo "FAIL: $f failed for a reason other than the gate:"
    echo "$out"
    status=1
  elif [ -n "$missing" ]; then
    echo "FAIL: $f was rejected by the gate, but not for the planted reason ($missing):"
    echo "$out"
    status=1
  else
    echo "ok: $f rejected by the gate"
  fi
done

# Negative controls for scripts/check-core: each case hands it one extra module under
# negative/seam/ to treat as part of the core or of the oracle, and it MUST then fail and name
# the planted violation. The untouched tree must pass, so a failure can only come from the
# extra module.
if ! out="$(scripts/check-core 2>&1)"; then
  echo "FAIL: scripts/check-core rejects the untouched tree:"
  echo "$out"
  status=1
fi
seam_case() { # <expected text> <check-core arguments...>
  local want="$1"; shift
  local name="${*: -1}"
  local out code
  out="$(scripts/check-core "$@" 2>&1)"
  code=$?
  if [ "$code" -eq 0 ]; then
    echo "FAIL: $name passed check-core, so the seam check is asleep"
    status=1
  elif ! grep -q "check-core FAIL" <<<"$out"; then
    echo "FAIL: $name failed for a reason other than check-core's verdict:"
    echo "$out"
    status=1
  elif ! grep -qF -- "$want" <<<"$out"; then
    echo "FAIL: $name was rejected by check-core, but not for the planted reason ($want):"
    echo "$out"
    status=1
  else
    echo "ok: $name rejected by check-core"
  fi
}
s=negative/seam
seam_case "Std.Internal.UV" --core $s/CoreDirectImport.lean
seam_case "Std.Async.TCP" --lib $s/Relay.lean --core $s/CoreTransitiveImport.lean
seam_case "Std.Internal.UV" --core $s/CorePublicImport.lean
seam_case "Std.Internal.UV" --core $s/CoreSameLineImport.lean
seam_case "BaseIO" --core $s/CoreBaseIO.lean
seam_case "implemented_by" --core $s/CoreHiddenSwap.lean
seam_case "implemented_by" --core $s/CoreSwap.lean
seam_case "implemented_by" --core $s/CoreModuleSwap.lean
seam_case "extern" --core $s/CoreExtern.lean
seam_case "unsafe" --core $s/CoreUnsafe.lean
seam_case "sorry" --core $s/CoreSorry.lean
seam_case "VouchCore.Wire" --oracle $s/OracleCoreImport.lean
seam_case "SharedHelpers" --lib $s/SharedHelpers.lean --oracle $s/OraclePublicImport.lean
seam_case "CoreRelay" --lib $s/CoreRelay.lean --oracle $s/OracleSameLineImport.lean

# Negative controls for the theorems themselves: each patch under negative/mutants/ plants a
# bug in a copy of the co-signer's wire handler, and the proofs in VouchCore/WireProofs.lean
# MUST then fail to compile, inside the safety proofs. The untouched copy must compile, so a
# rejection can only come from the planted bug.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
single_file() { # <Wire.lean> <output>: the handler and its proofs as one stand-alone module
  { echo "import VouchCore.Proofs"
    echo "import VouchCore.Hmac"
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
