/-! # VouchOracle: Zero-shared-code clean-room specification oracle

This module intentionally imports **nothing** from `Vouch` or `VouchCore` (enforced mechanically by
`scripts/check-core`). Instead of caching `lifetimeSpent`, `lastBlock`, or pruning `recent` spends
like `Vouch.Policy.Ledger`, `VouchOracle` keeps the entire chronological list of approved spends
and recomputes every cap directly from full history on every request, alongside an independent
clean-room wire encoder and decoder. -/

namespace VouchOracle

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

/-- Unpruned chronological history of all approved `(height, amount)` pairs, oldest first. -/
structure OracleHistory where
  configured : Bool := false
  vault : String := ""
  caps : OracleLimits := { perSpendCap := 0, windowCap := 0, windowLen := 0, lifetimeCap := 0 }
  approved : List (Nat × Nat) := []
  keySeed : Nat := 0x564F5543485F4B31
  deriving Repr, DecidableEq, Inhabited

def sumPairs : List (Nat × Nat) → Nat
  | [] => 0
  | (_, amt) :: rest => amt + sumPairs rest

def maxApprovedHeight : List (Nat × Nat) → Nat
  | [] => 0
  | (h, _) :: rest => Nat.max h (maxApprovedHeight rest)

def countsAt (winLen now : Nat) (entry : Nat × Nat) : Bool :=
  if winLen == 0 then true else decide (now < entry.1 + winLen)

/-- Clean-room policy evaluation from full unpruned history. -/
def evalFromHistory (caps : OracleLimits) (approved : List (Nat × Nat))
    (req : OracleSpendReq) : Except OracleDeny (List (Nat × Nat)) :=
  let lastH := maxApprovedHeight approved
  let activeInWindow := approved.filter (countsAt caps.windowLen req.height)
  let winSum := sumPairs activeInWindow
  let lifeSum := sumPairs approved
  if req.amount == 0 then
    .error .zero
  else if req.height < lastH then
    .error .nonMonotoneHeight
  else if req.amount > caps.perSpendCap then
    .error .overPerSpend
  else if winSum + req.amount > caps.windowCap then
    .error .overWindow
  else if lifeSum + req.amount > caps.lifetimeCap then
    .error .overLifetime
  else
    .ok (approved ++ [(req.height, req.amount)])
-- #endregion oracle_eval

/-- Active recent list in newest-first order as exposed on the wire response. -/
def activeRecentNewestFirst (winLen now : Nat) (approved : List (Nat × Nat)) : List (Nat × Nat) :=
  (approved.filter (countsAt winLen now)).reverse

/-! ## Independent clean-room wire codec -/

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

def takeVarNat (bytes : Array UInt8) (pos : Nat) : Option (Nat × Nat) :=
  let rec loop (idx : Nat) (shift : Nat) (acc : Nat) (fuel : Nat) : Option (Nat × Nat) :=
    match fuel with
    | 0 => none
    | fuel' + 1 =>
      if h : idx < bytes.size then
        let b := (bytes[idx]'h).toNat
        if b < 128 then
          some (acc + b * shift, idx + 1)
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
    if Nat.isValidChar cp then
      out := out.push (Char.ofNat cp)
      p := pNext
    else
      none
  pure (String.ofList out.toList, p)

def oracleMix64 (h x : UInt64) : UInt64 :=
  let z := (h ^^^ (x + 0x9e3779b97f4a7c15)) * 0xbf58476d1ce4e5b9
  let z := (z ^^^ (z >>> 27)) * 0x94d049bb133111eb
  z ^^^ (z >>> 31)

def oracleTag (seed : Nat) (vault : String) (caps : OracleLimits) (req : OracleSpendReq)
    (lastH lifeSum : Nat) : Nat :=
  let h0 : UInt64 := UInt64.ofNat seed
  let h1 := vault.toList.foldl (fun acc c => oracleMix64 acc (UInt64.ofNat c.toNat)) h0
  let h2 := oracleMix64 (oracleMix64 (oracleMix64 (oracleMix64 h1
    (UInt64.ofNat caps.perSpendCap))
    (UInt64.ofNat caps.windowCap))
    (UInt64.ofNat caps.windowLen))
    (UInt64.ofNat caps.lifetimeCap)
  let h3 := req.payee.toList.foldl (fun acc c => oracleMix64 acc (UInt64.ofNat c.toNat))
    (oracleMix64 (oracleMix64 h2 (UInt64.ofNat req.amount)) (UInt64.ofNat req.height))
  let h4 := oracleMix64 (oracleMix64 h3 (UInt64.ofNat lastH)) (UInt64.ofNat lifeSum)
  h4.toNat

def putLedgerSnapshot (lastH : Nat) (recent : List (Nat × Nat)) (lifeSum : Nat) : Array UInt8 :=
  let withHead := putVarNat lastH ++ putVarNat recent.length
  let withItems := recent.foldl (fun acc (blk, amt) => acc ++ putVarNat blk ++ putVarNat amt) withHead
  withItems ++ putVarNat lifeSum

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

/-- Track active snapshot list alongside full unpruned history so wire ledger snapshots can be compared byte-for-byte. -/
structure OracleWireModel where
  hist : OracleHistory := {}
  wireRecent : List (Nat × Nat) := []
  deriving Repr, DecidableEq, Inhabited

/-- Independent clean-room `ByteArray → ByteArray` wire handler. -/
def oracleHandleBytes (m : OracleWireModel) (raw : ByteArray) : OracleWireModel × ByteArray :=
  let b := raw.data
  let bad : OracleWireModel × ByteArray :=
    (m, ByteArray.mk (#[22] ++ putStr "malformed wire request"))
  if b.size == 0 then
    bad
  else
    match b[0]! with
    | 1 =>
      if b.size == 1 then (m, ByteArray.mk #[17]) else bad
    | 2 =>
      if b.size == 1 then
        let cfgByte : UInt8 := if m.hist.configured then 1 else 0
        let lastH := maxApprovedHeight m.hist.approved
        let life := sumPairs m.hist.approved
        let out := #[18, cfgByte] ++ putStr m.hist.vault ++
          putVarNat m.hist.caps.perSpendCap ++ putVarNat m.hist.caps.windowCap ++
          putVarNat m.hist.caps.windowLen ++ putVarNat m.hist.caps.lifetimeCap ++
          putLedgerSnapshot lastH m.wireRecent life
        (m, ByteArray.mk out)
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
                else if m.hist.configured then
                  -- The vault name and caps are fixed by the first well-formed configure the
                  -- co-signer ever receives. Every later one gets the one-byte reply 23
                  -- ("already configured") and changes nothing: not the caps, not the name,
                  -- not the record of what has been approved.
                  (m, ByteArray.mk #[23])
                else
                  let caps : OracleLimits :=
                    { perSpendCap := cReq, windowCap := cWin, windowLen := wLen, lifetimeCap := cLife }
                  let nextM : OracleWireModel :=
                    { m with hist := { m.hist with configured := true, vault := vault, caps := caps } }
                  let out := #[18, 1] ++ putStr vault ++
                    putVarNat cReq ++ putVarNat cWin ++ putVarNat wLen ++ putVarNat cLife ++
                    putLedgerSnapshot (maxApprovedHeight m.hist.approved) m.wireRecent
                      (sumPairs m.hist.approved)
                  (nextM, ByteArray.mk out)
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
              if !m.hist.configured then
                (m, ByteArray.mk #[21])
              else
                let req : OracleSpendReq := { amount := amt, height := hgt, payee := payee }
                match evalFromHistory m.hist.caps m.hist.approved req with
                | .error deny =>
                  let lastH := maxApprovedHeight m.hist.approved
                  let life := sumPairs m.hist.approved
                  let out := #[20, denyCode deny] ++ putLedgerSnapshot lastH m.wireRecent life
                  (m, ByteArray.mk out)
                | .ok nextApproved =>
                  let nextRecent :=
                    (hgt, amt) :: m.wireRecent.filter (countsAt m.hist.caps.windowLen hgt)
                  let life := sumPairs nextApproved
                  let tag := oracleTag m.hist.keySeed m.hist.vault m.hist.caps req hgt life
                  let nextM : OracleWireModel :=
                    { hist := { m.hist with approved := nextApproved }, wireRecent := nextRecent }
                  let out := #[19] ++ putLedgerSnapshot hgt nextRecent life ++ putVarNat tag
                  (nextM, ByteArray.mk out)
            else bad
          | none => bad
    | _ => bad

end VouchOracle
