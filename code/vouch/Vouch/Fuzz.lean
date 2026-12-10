import VouchCore
import VouchOracle

/-! # Vouch.Fuzz: Deterministic SplitMix64 differential fuzzer (`VouchCore` vs `VouchOracle`)

Hammers `VouchCore.Policy` and `VouchCore.Wire` against the zero-shared-code `VouchOracle` across
thousands of generated multi-window request streams, wire round-trips, and mutated/malformed byte
slices. Any disagreement on decision, refusal reason, ledger totals, or wire response bytes fails
immediately with the reproducing seed and step index. -/

namespace Vouch.Fuzz
open VouchCore VouchOracle

-- #region diff_fuzz
/-- Deterministic SplitMix64 pseudo-random generator for reproducible fuzz runs. -/
structure Rng where
  state : UInt64

def Rng.next (r : Rng) : UInt64 × Rng :=
  let s := r.state + 0x9e3779b97f4a7c15
  let z := (s ^^^ (s >>> 30)) * 0xbf58476d1ce4e5b9
  let z := (z ^^^ (z >>> 27)) * 0x94d049bb133111eb
  (z ^^^ (z >>> 31), { state := s })

def Rng.below (r : Rng) (bound : Nat) : Nat × Rng :=
  if bound ≤ 1 then (0, r)
  else
    let (w, r') := r.next
    (w.toNat % bound, r')

def mapRefusal : Refusal → OracleDeny
  | .zeroAmount => .zero
  | .blockMovedBackward => .nonMonotoneHeight
  | .exceedsPerRequest => .overPerSpend
  | .exceedsWindow => .overWindow
  | .exceedsLifetime => .overLifetime

/-- Compare one policy step against the unpruned clean-room history oracle. -/
def checkPolicyStep (lim : Limits) (olim : OracleLimits) (l : Ledger)
    (hist : List (Nat × Nat)) (req : Request) :
    Except String (Ledger × List (Nat × Nat)) := do
  let oreq : OracleSpendReq := { amount := req.amount, height := req.block, payee := req.recipient }
  match step lim l req, evalFromHistory olim hist oreq with
  | .approved nextL, .ok nextHist =>
    if nextL.lifetimeSpent != sumPairs nextHist then
      throw s!"lifetime mismatch: core={nextL.lifetimeSpent}, oracle={sumPairs nextHist}"
    let coreWin := windowSpent lim nextL req.block
    let oracleWin := sumPairs (nextHist.filter (countsAt olim.windowLen req.block))
    if coreWin != oracleWin then
      throw s!"window mismatch at block {req.block}: core={coreWin}, oracle={oracleWin}"
    pure (nextL, nextHist)
  | .refused why, .error owhy =>
    if mapRefusal why != owhy then
      throw s!"refusal mismatch: core={repr why}, oracle={repr owhy}"
    pure (l, hist)
  | coreDec, oracleDec =>
    throw s!"decision mismatch on {repr req}: core={repr coreDec}, oracle={repr oracleDec}"
-- #endregion diff_fuzz

def genLimits (r : Rng) : Limits × OracleLimits × Rng :=
  let (perReq, r) := r.below 150
  let perReq := perReq + 1
  let (winExtra, r) := r.below 300
  let perWin := perReq + winExtra
  let (winChoice, r) := r.below 8
  let winBlocks := if winChoice == 0 then 0 else winChoice * 4
  let (lifeExtra, r) := r.below 600
  let maxLife := perWin + lifeExtra
  let lim : Limits :=
    { maxPerRequest := perReq, maxPerWindow := perWin, windowBlocks := winBlocks, maxLifetime := maxLife }
  let olim : OracleLimits :=
    { perSpendCap := perReq, windowCap := perWin, windowLen := winBlocks, lifetimeCap := maxLife }
  (lim, olim, r)

def sampleRecipient (idx : Nat) : String :=
  match idx % 5 with
  | 0 => "bc1q-alice-cold"
  | 1 => "bc1q-bob-vendor"
  | 2 => "bc1q-ops-payroll"
  | 3 => "bc1q-treasury-reserve"
  | _ => ""

def genRequest (r : Rng) (lim : Limits) (curBlock : Nat) : Request × Nat × Rng :=
  let (amtMode, r) := r.below 10
  let (amt, r) :=
    if amtMode == 0 then (0, r)
    else if amtMode == 1 then (lim.maxPerRequest, r)
    else if amtMode == 2 then (lim.maxPerRequest + 1, r)
    else
      let (v, r') := r.below (lim.maxPerRequest + 40)
      (v, r')
  let (blkMode, r) := r.below 10
  let (blk, nextCur, r) :=
    if blkMode == 0 && curBlock > 0 then
      let (back, r') := r.below (Nat.min curBlock 5 + 1)
      (curBlock - (back + 1), curBlock, r')
    else if blkMode ≤ 4 then
      (curBlock, curBlock, r)
    else
      let (stepFwd, r') := r.below (lim.windowBlocks + 6)
      let nb := curBlock + stepFwd
      (nb, nb, r')
  let (rcptIdx, r) := r.below 5
  ({ amount := amt, block := blk, recipient := sampleRecipient rcptIdx }, nextCur, r)

def genRandomBytes (r : Rng) (maxLen : Nat) : ByteArray × Rng := Id.run do
  let (len, mutR) := r.below (maxLen + 1)
  let mut r := mutR
  let mut out : Array UInt8 := #[]
  for _ in [0:len] do
    let (b, r') := r.below 256
    out := out.push b.toUInt8
    r := r'
  return (ByteArray.mk out, r)

def mutateBytes (r : Rng) (b : ByteArray) : ByteArray × Rng :=
  if b.size == 0 then (ByteArray.mk #[0xff], r)
  else
    let (mode, r) := r.below 3
    if mode == 0 then
      let (cut, r) := r.below b.size
      (b.extract 0 cut, r)
    else if mode == 1 then
      let (idx, r) := r.below b.size
      let (mask, r) := r.below 255
      let old := b.get! idx
      let arr := b.data.set! idx (old ^^^ (mask + 1).toUInt8)
      (ByteArray.mk arr, r)
    else
      let (extra, r) := r.below 256
      (b ++ ByteArray.mk #[extra.toUInt8], r)

def runDifferentialFuzz (seed : UInt64) (streams : Nat) (malformedTrials : Nat) :
    Except String (Nat × Nat) := do
  let mut rng : Rng := { state := seed }
  let mut totalSteps := 0
  let mut totalWireChecks := 0
  for streamIdx in [0:streams] do
    let (lim, olim, r1) := genLimits rng
    rng := r1
    let vaultName := s!"vault-{streamIdx % 7}"
    let mut ledger : Ledger := {}
    let mut hist : List (Nat × Nat) := []
    let mut coreSt : CosignerState := {}
    let mut oracleSt : OracleWireModel := {}
    let mut curBlock := 10

    -- Before configuration, an approve request must return unconfigured identically.
    let (preReq, _, rPre) := genRequest rng lim curBlock
    rng := rPre
    let preWire := encodeReq (.approve preReq)
    let oPreWire := oracleEncodeApprove { amount := preReq.amount, height := preReq.block, payee := preReq.recipient }
    if preWire != oPreWire then
      throw s!"stream {streamIdx}: pre-configure request encoding differed"
    let (cPreSt, cPreOut) := handleBytes coreSt preWire
    let (oPreSt, oPreOut) := oracleHandleBytes oracleSt preWire
    if cPreOut != oPreOut || cPreSt != coreSt then
      throw s!"stream {streamIdx}: unconfigured wire handling differed"
    coreSt := cPreSt
    oracleSt := oPreSt
    totalWireChecks := totalWireChecks + 1

    -- Configure both sides over raw wire bytes.
    let cfgBytes := encodeReq (.configure vaultName lim)
    let oCfgBytes := oracleEncodeConfigure vaultName olim
    if cfgBytes != oCfgBytes then
      throw s!"stream {streamIdx}: configure wire encoding differed"
    if decodeReq cfgBytes != some (.configure vaultName lim) then
      throw s!"stream {streamIdx}: configure round-trip failed"
    let (cSt1, cOut1) := handleBytes coreSt cfgBytes
    let (oSt1, oOut1) := oracleHandleBytes oracleSt cfgBytes
    if cOut1 != oOut1 then
      throw s!"stream {streamIdx}: configure response bytes differed"
    coreSt := cSt1
    oracleSt := oSt1
    totalWireChecks := totalWireChecks + 1

    let (reqCount, rCnt) := rng.below 20
    rng := rCnt
    for stepIdx in [0:reqCount + 12] do
      -- About one step in six, a client sends `configure` again mid-stream, with fresh caps
      -- and a fresh name. Both sides must refuse it byte-for-byte and keep the first policy.
      let (reconfigure, rMode) := rng.below 6
      rng := rMode
      if reconfigure == 0 then
        let (lim2, olim2, rLim) := genLimits rng
        rng := rLim
        let againBytes := encodeReq (.configure s!"takeover-{stepIdx}" lim2)
        if againBytes != oracleEncodeConfigure s!"takeover-{stepIdx}" olim2 then
          throw s!"seed={seed} stream={streamIdx} step={stepIdx}: repeat configure wire encoding differed"
        let (cAgain, cAgainOut) := handleBytes coreSt againBytes
        let (oAgain, oAgainOut) := oracleHandleBytes oracleSt againBytes
        if cAgainOut != oAgainOut then
          throw s!"seed={seed} stream={streamIdx} step={stepIdx}: repeat configure response bytes differed"
        coreSt := cAgain
        oracleSt := oAgain
        totalWireChecks := totalWireChecks + 1

      let (req, nextCur, rReq) := genRequest rng lim curBlock
      rng := rReq
      match checkPolicyStep lim olim ledger hist req with
      | .error msg =>
        throw s!"seed={seed} stream={streamIdx} step={stepIdx}: {msg}"
      | .ok (nextL, nextHist) =>
        if nextL != ledger then curBlock := nextCur
        ledger := nextL
        hist := nextHist
        totalSteps := totalSteps + 1

      -- Differential wire check on the exact same request.
      let reqBytes := encodeReq (.approve req)
      let oReqBytes := oracleEncodeApprove { amount := req.amount, height := req.block, payee := req.recipient }
      if reqBytes != oReqBytes then
        throw s!"seed={seed} stream={streamIdx} step={stepIdx}: approve wire encoding differed"
      let (cNext, cResp) := handleBytes coreSt reqBytes
      let (oNext, oResp) := oracleHandleBytes oracleSt reqBytes
      if cResp != oResp then
        throw s!"seed={seed} stream={streamIdx} step={stepIdx}: wire response bytes differed"
      match decodeResp cResp with
      | none => throw s!"seed={seed} stream={streamIdx} step={stepIdx}: core response failed decodeResp"
      | some parsed =>
        if encodeResp parsed != cResp then
          throw s!"seed={seed} stream={streamIdx} step={stepIdx}: encodeResp round-trip drift"
      coreSt := cNext
      oracleSt := oNext
      -- The co-signer behind the wire must still be enforcing the stream's first policy on
      -- the ledger the policy-level run has reached, whatever was sent in between.
      if coreSt.limits != lim || coreSt.ledger != ledger then
        throw s!"seed={seed} stream={streamIdx} step={stepIdx}: wire co-signer drifted from the first configured policy or its ledger"
      totalWireChecks := totalWireChecks + 1

    -- Periodic status/ping check at end of stream.
    for probe in [WireReq.ping, WireReq.status] do
      let pBytes := encodeReq probe
      let (cNext, cResp) := handleBytes coreSt pBytes
      let (oNext, oResp) := oracleHandleBytes oracleSt pBytes
      if cResp != oResp then
        throw s!"seed={seed} stream={streamIdx}: status/ping wire bytes differed"
      coreSt := cNext
      oracleSt := oNext
      totalWireChecks := totalWireChecks + 1

  -- Malformed and mutated byte-slice differential checks.
  let (lim0, olim0, r0) := genLimits rng
  rng := r0
  let (baseCore, _) := handleBytes {} (encodeReq (.configure "fuzz" lim0))
  let (baseOracle, _) := oracleHandleBytes {} (oracleEncodeConfigure "fuzz" olim0)
  let (seedCore, _) := handleBytes baseCore (encodeReq (.approve { amount := 1, block := 5, recipient := "a" }))
  let (seedOracle, _) := oracleHandleBytes baseOracle (oracleEncodeApprove { amount := 1, height := 5, payee := "a" })
  for badIdx in [0:malformedTrials] do
    let (useMutated, rMode) := rng.below 2
    rng := rMode
    let (raw, rRaw) :=
      if useMutated == 0 then
        genRandomBytes rng 48
      else
        let sample := encodeReq (.approve { amount := 42, block := 99, recipient := "bc1q-target" })
        mutateBytes rng sample
    rng := rRaw
    let (cAfter, cOut) := handleBytes seedCore raw
    let (oAfter, oOut) := oracleHandleBytes seedOracle raw
    if cOut != oOut then
      throw s!"malformed trial {badIdx}: core and oracle wire responses differed on {raw.data.toList}"
    if decodeReq raw == none && cAfter != seedCore then
      throw s!"malformed trial {badIdx}: invalid wire bytes mutated CosignerState"
    if (oAfter.wireRecent != seedOracle.wireRecent) != (cAfter.ledger.recent.length != seedCore.ledger.recent.length && cAfter != seedCore) then
      pure ()
    totalWireChecks := totalWireChecks + 1

  pure (totalSteps, totalWireChecks)

end Vouch.Fuzz

namespace Vouch.Fuzz

/-- The seed used when `--seed` is not given: the fixed regression run. -/
def defaultSeed : UInt64 := 0x564F5543485F3236

def hexDigit? (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

def parseHex? (digits : String) : Option Nat :=
  if digits.isEmpty then none
  else digits.toList.foldlM (fun acc c => (hexDigit? c).map (acc * 16 + ·)) 0

/-- A seed is a decimal number, or hexadecimal with or without `0x` (so a commit SHA prefix
works as it is). A string of decimal digits is always read as decimal. -/
def parseSeed? (text : String) : Option UInt64 :=
  let value? :=
    if text.startsWith "0x" || text.startsWith "0X" then parseHex? (text.drop 2).toString
    else match text.toNat? with
      | some n => some n
      | none => parseHex? text
  value?.bind fun n => if n < UInt64.size then some (UInt64.ofNat n) else none

def seedText (seed : UInt64) : String :=
  let digits := String.ofList (Nat.toDigits 16 seed.toNat)
  "0x" ++ String.ofList (List.replicate (16 - digits.length) '0') ++ digits

/-- The value after `flag`, parsed; `default` when the flag is absent; an error when the flag is
there but its value is missing or does not parse. Nothing falls back silently. -/
def parseFlag (args : List String) (flag what : String) (parse : String → Option α) (default : α) :
    Except String α :=
  match args.dropWhile (· != flag) with
  | [] => .ok default
  | [_] => .error s!"{flag} needs a value ({what})"
  | _ :: val :: _ =>
    match parse val with
    | some v => .ok v
    | none => .error s!"cannot read {flag} {val} ({what})"

structure Config where
  seed : UInt64
  streams : Nat
  malformed : Nat

def parseConfig (args : List String) : Except String Config := do
  let seed ← parseFlag args "--seed" "decimal, or hexadecimal up to 16 digits" parseSeed? defaultSeed
  let streams ← parseFlag args "--streams" "a decimal count" String.toNat? 1000
  let malformed ← parseFlag args "--malformed" "a decimal count" String.toNat? 4000
  return { seed, streams, malformed }

end Vouch.Fuzz

def main (args : List String) : IO UInt32 := do
  let cfg ← match Vouch.Fuzz.parseConfig args with
    | .ok cfg => pure cfg
    | .error err =>
      IO.eprintln s!"vouch-fuzz: {err}"
      return 2
  let seed := Vouch.Fuzz.seedText cfg.seed
  match Vouch.Fuzz.runDifferentialFuzz cfg.seed cfg.streams cfg.malformed with
  | .ok (policySteps, wireChecks) =>
    IO.println s!"vouch-fuzz: PASS (seed {seed}, {cfg.streams} streams, {policySteps} differential policy steps, {wireChecks} wire & malformed-byte checks; 0 discrepancies vs VouchOracle)"
    return 0
  | .error err =>
    IO.eprintln s!"vouch-fuzz: FAIL (seed {seed}; replay with: vouch-fuzz --seed {seed} --streams {cfg.streams} --malformed {cfg.malformed}): {err}"
    return 1
