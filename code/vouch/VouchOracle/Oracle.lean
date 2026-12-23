/-! # VouchOracle: Independent clean-room specification oracle

This module imports **nothing** outside `Init` and `VouchOracle` (enforced mechanically by
`scripts/check-core`). It is written directly from the prose specification rather than mirroring
`VouchCore`:

- **No pruned cache or incremental `wireRecent`:** `OracleState` stores only the append-only log
  of all approved `(height, amount)` events and derives every window sum and wire snapshot from
  scratch on each request.
- **Window-floor interval arithmetic:** Instead of checking `now < block + windowBlocks`, active
  spends are selected via the inclusive lower height bound `windowFloor = (now + 1) - windowLen`.
- **Declarative violation table + post-condition check:** Evaluates all five policy constraints
  independently rather than copying `Vouch.Policy.step`'s nested `if`-chain, and verifies the
  resulting history satisfies every bound before approving.
- **Independent Unicode scalar range & canonical LEB128 cursor parser:** Checks Unicode scalar
  bounds (`≤ 0xD7FF` or `0xE000..0x10FFFF`) directly and rejects overlong varints.
- **Independent pure-functional FIPS 180-4 SHA-256 & RFC 2104 HMAC-SHA256:** Implemented as a
  functional state-record fold over 64-word schedules, verified against RFC 4231 test vectors. -/

namespace VouchOracle

/-- Shared Stage 1 development HMAC key (mirrors the spec's default key). -/
def oracleDefaultKey : ByteArray :=
  "vouch-stage1-cosigner-hmac-key01".toUTF8

-- #region oracle_eval
structure OracleLimits where
  perSpendCap : Nat
  windowCap : Nat
  windowLen : Nat
  lifetimeCap : Nat
  deriving Repr, DecidableEq, Inhabited

structure OracleSpendReq where
  amount : Nat
  height : Nat
  payee : String
  deriving Repr, DecidableEq

inductive OracleDeny where
  | zero
  | nonMonotoneHeight
  | overPerSpend
  | overWindow
  | overLifetime
  deriving Repr, DecidableEq

/-- Append-only log of all approved `(height, amount)` pairs, oldest first. No pruned cache. -/
structure OracleHistory where
  configured : Bool := false
  vault : String := ""
  caps : OracleLimits := { perSpendCap := 0, windowCap := 0, windowLen := 0, lifetimeCap := 0 }
  approved : List (Nat × Nat) := []
  macKey : ByteArray := oracleDefaultKey
  deriving Inhabited

def sumAmounts (entries : List (Nat × Nat)) : Nat :=
  entries.foldl (fun acc e => acc + e.2) 0

def highestBlock (entries : List (Nat × Nat)) : Nat :=
  entries.foldl (fun acc e => if e.1 > acc then e.1 else acc) 0

/-- Inclusive lower block-height bound of the `winLen`-block window ending at `now`.
When `winLen = 0`, every historical spend counts (floor = `0`). -/
def windowFloor (winLen now : Nat) : Nat :=
  if winLen == 0 then 0 else (now + 1) - winLen

/-- Spends from the full unpruned log whose block height falls inside the window ending at `now`. -/
def activeEntries (winLen now : Nat) (entries : List (Nat × Nat)) : List (Nat × Nat) :=
  if winLen == 0 then
    entries
  else
    let lo := windowFloor winLen now
    entries.filter fun e => lo ≤ e.1

/-- Collect every policy violation independently from the full history and proposed spend. -/
def collectViolations (caps : OracleLimits) (approved : List (Nat × Nat))
    (req : OracleSpendReq) : List OracleDeny :=
  let proposed := approved ++ [(req.height, req.amount)]
  let priorMax := highestBlock approved
  let proposedWindowSum := sumAmounts (activeEntries caps.windowLen req.height proposed)
  let proposedLifetimeSum := sumAmounts proposed
  let checks : List (Bool × OracleDeny) :=
    [ (req.amount == 0, .zero)
    , (req.height < priorMax, .nonMonotoneHeight)
    , (req.amount > caps.perSpendCap, .overPerSpend)
    , (proposedWindowSum > caps.windowCap, .overWindow)
    , (proposedLifetimeSum > caps.lifetimeCap, .overLifetime) ]
  checks.filterMap fun (failed, reason) => if failed then some reason else none

/-- Clean-room policy evaluation directly from the unpruned history. -/
def evalFromHistory (caps : OracleLimits) (approved : List (Nat × Nat))
    (req : OracleSpendReq) : Except OracleDeny (List (Nat × Nat)) :=
  match collectViolations caps approved req with
  | firstViolation :: _ => .error firstViolation
  | [] => .ok (approved ++ [(req.height, req.amount)])
-- #endregion oracle_eval

/-- Active recent list in newest-first order derived purely from full history at `atHeight`. -/
def snapshotRecent (winLen atHeight : Nat) (approved : List (Nat × Nat)) : List (Nat × Nat) :=
  (activeEntries winLen atHeight approved).reverse

/-! ## Independent pure-functional SHA-256 & HMAC-SHA256 (FIPS 180-4 / RFC 2104) -/

private structure ShaRegs where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  e : UInt32
  f : UInt32
  g : UInt32
  h : UInt32

private def initRegs : ShaRegs :=
  { a := 0x6a09e667, b := 0xbb67ae85, c := 0x3c6ef372, d := 0xa54ff53a
  , e := 0x510e527f, f := 0x9b05688c, g := 0x1f83d9ab, h := 0x5be0cd19 }

private def roundConstants : List UInt32 :=
  [ 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
  , 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
  , 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
  , 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
  , 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
  , 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
  , 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
  , 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2 ]

private def ror (x n : UInt32) : UInt32 :=
  (x >>> n) ||| (x <<< (32 - n))

private def s0 (x : UInt32) : UInt32 := ror x 7 ^^^ ror x 18 ^^^ (x >>> 3)
private def s1 (x : UInt32) : UInt32 := ror x 17 ^^^ ror x 19 ^^^ (x >>> 10)
private def capS0 (x : UInt32) : UInt32 := ror x 2 ^^^ ror x 13 ^^^ ror x 22
private def capS1 (x : UInt32) : UInt32 := ror x 6 ^^^ ror x 11 ^^^ ror x 25

private def addRegs (x y : ShaRegs) : ShaRegs :=
  { a := x.a + y.a, b := x.b + y.b, c := x.c + y.c, d := x.d + y.d
  , e := x.e + y.e, f := x.f + y.f, g := x.g + y.g, h := x.h + y.h }

private def stepReg (st : ShaRegs) (k w : UInt32) : ShaRegs :=
  let ch := (st.e &&& st.f) ^^^ ((~~~st.e) &&& st.g)
  let maj := (st.a &&& st.b) ^^^ (st.a &&& st.c) ^^^ (st.b &&& st.c)
  let temp1 := st.h + capS1 st.e + ch + k + w
  let temp2 := capS0 st.a + maj
  { a := temp1 + temp2, b := st.a, c := st.b, d := st.c
  , e := st.d + temp1, f := st.e, g := st.f, h := st.g }

private def bytesToWordsBE : List UInt8 → List UInt32
  | b0 :: b1 :: b2 :: b3 :: rest =>
    let w := (b0.toUInt32 <<< 24) ||| (b1.toUInt32 <<< 16) ||| (b2.toUInt32 <<< 8) ||| b3.toUInt32
    w :: bytesToWordsBE rest
  | _ => []

private def expandSchedule (init16 : List UInt32) : List UInt32 :=
  let rec go (remaining : Nat) (revW : Array UInt32) : List UInt32 :=
    match remaining with
    | 0 => revW.toList
    | n + 1 =>
      let i := revW.size
      let next := s1 revW[i - 2]! + revW[i - 7]! + s0 revW[i - 15]! + revW[i - 16]!
      go n (revW.push next)
  go 48 init16.toArray

private def compressWords (st : ShaRegs) (block16 : List UInt32) : ShaRegs :=
  let sched := expandSchedule block16
  let folded := (roundConstants.zip sched).foldl (fun acc (k, w) => stepReg acc k w) st
  addRegs st folded

private def chunk16 : Nat → List UInt32 → List (List UInt32)
  | 0, _ => []
  | fuel + 1, ws =>
    if ws.isEmpty then []
    else ws.take 16 :: chunk16 fuel (ws.drop 16)

private def wordToBytesBE (w : UInt32) : List UInt8 :=
  [ ((w >>> 24) &&& 0xff).toUInt8
  , ((w >>> 16) &&& 0xff).toUInt8
  , ((w >>> 8) &&& 0xff).toUInt8
  , (w &&& 0xff).toUInt8 ]

private def u64ToBytesBE (n : Nat) : List UInt8 :=
  [ ((n >>> 56) &&& 0xff).toUInt8
  , ((n >>> 48) &&& 0xff).toUInt8
  , ((n >>> 40) &&& 0xff).toUInt8
  , ((n >>> 32) &&& 0xff).toUInt8
  , ((n >>> 24) &&& 0xff).toUInt8
  , ((n >>> 16) &&& 0xff).toUInt8
  , ((n >>> 8) &&& 0xff).toUInt8
  , (n &&& 0xff).toUInt8 ]

/-- Independent pure-functional FIPS 180-4 SHA-256 returning 32 bytes. -/
def oracleSha256 (msg : ByteArray) : ByteArray :=
  let raw := msg.data.toList
  let rem := (raw.length + 1) % 64
  let padZeros := if rem ≤ 56 then 56 - rem else 120 - rem
  let padded := raw ++ (0x80 :: List.replicate padZeros 0) ++ u64ToBytesBE (raw.length * 8)
  let words := bytesToWordsBE padded
  let blocks := chunk16 (words.length / 16 + 1) words
  let final := blocks.foldl compressWords initRegs
  let out :=
    wordToBytesBE final.a ++ wordToBytesBE final.b ++ wordToBytesBE final.c ++ wordToBytesBE final.d ++
    wordToBytesBE final.e ++ wordToBytesBE final.f ++ wordToBytesBE final.g ++ wordToBytesBE final.h
  ByteArray.mk out.toArray

/-- Independent pure-functional RFC 2104 HMAC-SHA256 returning 32 bytes. -/
def oracleHmacSha256 (key msg : ByteArray) : ByteArray :=
  let normKey := (if key.size > 64 then oracleSha256 key else key).data.toList
  let key64 := normKey ++ List.replicate (64 - normKey.length) 0
  let innerPad := ByteArray.mk (key64.map (· ^^^ 0x36)).toArray
  let outerPad := ByteArray.mk (key64.map (· ^^^ 0x5c)).toArray
  oracleSha256 (outerPad ++ oracleSha256 (innerPad ++ msg))

private def beBytesToNat (b : ByteArray) : Nat :=
  b.data.toList.foldl (fun acc byte => acc * 256 + byte.toNat) 0

/-! ## Independent canonical LEB128 & wire codec -/

/-- Direct Unicode scalar check from the Unicode specification (no `Nat.isValidChar` call). -/
def isUnicodeScalar (cp : Nat) : Bool :=
  cp ≤ 0xD7FF || (0xE000 ≤ cp && cp ≤ 0x10FFFF)

def putVarNat (x : Nat) : Array UInt8 :=
  let rec loop (v : Nat) (fuel : Nat) (acc : Array UInt8) : Array UInt8 :=
    match fuel with
    | 0 => acc.push v.toUInt8
    | fuel' + 1 =>
      if v < 128 then
        acc.push v.toUInt8
      else
        let low : UInt8 := (128 + (v % 128)).toUInt8
        loop (v / 128) fuel' (acc.push low)
  loop x (x + 1) #[]

/-- Cursor-based canonical unsigned LEB128 decoder: rejects overlong encodings whose final
byte is `0x00` after a continuation byte. -/
def takeVarNat (bytes : Array UInt8) (pos : Nat) : Option (Nat × Nat) :=
  let rec loop (idx : Nat) (shift : Nat) (acc : Nat) (fuel : Nat) : Option (Nat × Nat) :=
    match fuel with
    | 0 => none
    | fuel' + 1 =>
      if h : idx < bytes.size then
        let b := (bytes[idx]'h).toNat
        if b < 128 then
          if idx > pos && b == 0 then none
          else some (acc + b * shift, idx + 1)
        else
          loop (idx + 1) (shift * 128) (acc + (b - 128) * shift) fuel'
      else
        none
  loop pos 1 0 (bytes.size - pos)

def putStr (s : String) : Array UInt8 :=
  let chars := s.toList
  chars.foldl (fun acc c => acc ++ putVarNat c.toNat) (putVarNat chars.length)

def takeStr (bytes : Array UInt8) (pos : Nat) : Option (String × Nat) := do
  let (n, p0) ← takeVarNat bytes pos
  let mut p := p0
  let mut out : Array Char := #[]
  for _ in [0:n] do
    let (cp, pNext) ← takeVarNat bytes p
    if isUnicodeScalar cp then
      out := out.push (Char.ofNat cp)
      p := pNext
    else
      none
  pure (String.ofList out.toList, p)

def putLedgerSnapshot (lastH : Nat) (recent : List (Nat × Nat)) (lifeSum : Nat) : Array UInt8 :=
  let withHead := putVarNat lastH ++ putVarNat recent.length
  let withItems := recent.foldl (fun acc (blk, amt) => acc ++ putVarNat blk ++ putVarNat amt) withHead
  withItems ++ putVarNat lifeSum

def oracleApprovalTag (key : ByteArray) (vault : String) (caps : OracleLimits)
    (req : OracleSpendReq) (lastH : Nat) (recent : List (Nat × Nat)) (lifeSum : Nat) : Nat :=
  let payload := ByteArray.mk (
    "VOUCH-APPROVAL-V1".toUTF8.data ++
    putStr vault ++
    putVarNat caps.perSpendCap ++ putVarNat caps.windowCap ++
    putVarNat caps.windowLen ++ putVarNat caps.lifetimeCap ++
    putVarNat req.amount ++ putVarNat req.height ++ putStr req.payee ++
    putLedgerSnapshot lastH recent lifeSum)
  beBytesToNat (oracleHmacSha256 key payload)

def denyCode : OracleDeny → UInt8
  | .zero => 0
  | .nonMonotoneHeight => 1
  | .overPerSpend => 2
  | .overWindow => 3
  | .overLifetime => 4

def oracleEncodePing : ByteArray := ByteArray.mk #[1]
def oracleEncodeStatus : ByteArray := ByteArray.mk #[2]

def oracleEncodeConfigure (vault : String) (caps : OracleLimits) : ByteArray :=
  ByteArray.mk (#[3] ++ putStr vault ++
    putVarNat caps.perSpendCap ++ putVarNat caps.windowCap ++
    putVarNat caps.windowLen ++ putVarNat caps.lifetimeCap)

def oracleEncodeApprove (req : OracleSpendReq) : ByteArray :=
  ByteArray.mk (#[4] ++ putVarNat req.amount ++ putVarNat req.height ++ putStr req.payee)

/-- Independent clean-room `ByteArray → ByteArray` wire handler operating directly on unpruned
`OracleHistory` (recomputing active recent snapshots from full history every time). -/
def oracleHandleBytes (st : OracleHistory) (raw : ByteArray) : OracleHistory × ByteArray :=
  let b := raw.data
  let bad : OracleHistory × ByteArray :=
    (st, ByteArray.mk (#[22] ++ putStr "malformed wire request"))
  if b.size == 0 then
    bad
  else
    match b[0]! with
    | 1 =>
      if b.size == 1 then (st, ByteArray.mk #[17]) else bad
    | 2 =>
      if b.size == 1 then
        let cfgByte : UInt8 := if st.configured then 1 else 0
        let lastH := highestBlock st.approved
        let life := sumAmounts st.approved
        let recent := snapshotRecent st.caps.windowLen lastH st.approved
        let out := #[18, cfgByte] ++ putStr st.vault ++
          putVarNat st.caps.perSpendCap ++ putVarNat st.caps.windowCap ++
          putVarNat st.caps.windowLen ++ putVarNat st.caps.lifetimeCap ++
          putLedgerSnapshot lastH recent life
        (st, ByteArray.mk out)
      else bad
    | 3 =>
      match takeStr b 1 with
      | none => bad
      | some (vault, p1) =>
        match takeVarNat b p1 with
        | none => bad
        | some (cReq, p2) =>
          match takeVarNat b p2 with
          | none => bad
          | some (cWin, p3) =>
            match takeVarNat b p3 with
            | none => bad
            | some (wLen, p4) =>
              match takeVarNat b p4 with
              | some (cLife, p5) =>
                if p5 != b.size then
                  bad
                else if st.configured then
                  (st, ByteArray.mk #[23])
                else
                  let caps : OracleLimits :=
                    { perSpendCap := cReq, windowCap := cWin, windowLen := wLen, lifetimeCap := cLife }
                  let nextSt : OracleHistory :=
                    { st with configured := true, vault := vault, caps := caps }
                  let lastH := highestBlock st.approved
                  let recent := snapshotRecent wLen lastH st.approved
                  let out := #[18, 1] ++ putStr vault ++
                    putVarNat cReq ++ putVarNat cWin ++ putVarNat wLen ++ putVarNat cLife ++
                    putLedgerSnapshot lastH recent (sumAmounts st.approved)
                  (nextSt, ByteArray.mk out)
              | none => bad
    | 4 =>
      match takeVarNat b 1 with
      | none => bad
      | some (amt, p1) =>
        match takeVarNat b p1 with
        | none => bad
        | some (hgt, p2) =>
          match takeStr b p2 with
          | some (payee, p3) =>
            if p3 == b.size then
              if !st.configured then
                (st, ByteArray.mk #[21])
              else
                let req : OracleSpendReq := { amount := amt, height := hgt, payee := payee }
                match evalFromHistory st.caps st.approved req with
                | .error deny =>
                  let lastH := highestBlock st.approved
                  let life := sumAmounts st.approved
                  let recent := snapshotRecent st.caps.windowLen lastH st.approved
                  let out := #[20, denyCode deny] ++ putLedgerSnapshot lastH recent life
                  (st, ByteArray.mk out)
                | .ok nextApproved =>
                  let life := sumAmounts nextApproved
                  let nextRecent := snapshotRecent st.caps.windowLen hgt nextApproved
                  let tag := oracleApprovalTag st.macKey st.vault st.caps req hgt nextRecent life
                  let nextSt : OracleHistory := { st with approved := nextApproved }
                  let out := #[19] ++ putLedgerSnapshot hgt nextRecent life ++ putVarNat tag
                  (nextSt, ByteArray.mk out)
            else bad
          | none => bad
    | _ => bad

end VouchOracle
