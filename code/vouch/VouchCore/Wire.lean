import VouchCore.Policy

/-! # VouchCore.Wire: Pure `ByteArray → ByteArray` co-signer wire protocol

Both the Part II localhost TCP co-signer (`VouchCosigner`) and the Part III `silo-os` vsock enclave
speak this exact pure byte protocol. No sockets, clocks, or `IO` appear here: decoding a request,
advancing `CosignerState`, computing the keyed approval tag, and encoding the response are total
pure functions. -/

namespace VouchCore

-- #region wire_types
/-- Pure state held inside the co-signer across wire requests. -/
structure CosignerState where
  configured : Bool := false
  vaultName : String := ""
  limits : Limits := { maxPerRequest := 0, maxPerWindow := 0, windowBlocks := 0, maxLifetime := 0 }
  ledger : Ledger := {}
  keySeed : Nat := 0x564F5543485F4B31
  deriving Repr, DecidableEq, Inhabited

/-- Request message sent from the Vouch app to the co-signer. -/
inductive WireReq where
  | ping
  | status
  | configure (vaultName : String) (limits : Limits)
  | approve (req : Request)
  deriving Repr, DecidableEq

/-- Response message returned from the co-signer to the Vouch app. -/
inductive WireResp where
  | pong
  | state (configured : Bool) (vaultName : String) (limits : Limits) (ledger : Ledger)
  | approved (ledger : Ledger) (authTag : Nat)
  | refused (reason : Refusal) (ledger : Ledger)
  | unconfigured
  | badRequest (detail : String)
  | alreadyConfigured
  deriving Repr, DecidableEq
-- #endregion wire_types

/-! ## LEB128 & structural byte primitives -/

/-- Unsigned LEB128 encoding of an arbitrary `Nat`. -/
def encodeNat (n : Nat) : List UInt8 :=
  if n < 128 then
    [n.toUInt8]
  else
    (128 + (n % 128)).toUInt8 :: encodeNat (n / 128)
termination_by n

/-- Bounded-fuel unsigned LEB128 decoder. -/
def decodeNatAux : Nat → List UInt8 → Option (Nat × List UInt8)
  | 0, _ => none
  | _ + 1, [] => none
  | fuel + 1, b :: rest =>
    let v := b.toNat
    if v < 128 then
      some (v, rest)
    else
      match decodeNatAux fuel rest with
      | some (hi, rest') => some ((v - 128) + 128 * hi, rest')
      | none => none

/-- Decode one LEB128 `Nat` from the front of `bs`. -/
def decodeNat (bs : List UInt8) : Option (Nat × List UInt8) :=
  decodeNatAux bs.length bs

def encodeBool : Bool → List UInt8
  | false => [0]
  | true => [1]

def decodeBool : List UInt8 → Option (Bool × List UInt8)
  | 0 :: rest => some (false, rest)
  | 1 :: rest => some (true, rest)
  | _ => none

def encodeChars : List Char → List UInt8
  | [] => []
  | c :: cs => encodeNat c.toNat ++ encodeChars cs

def decodeChars : Nat → List UInt8 → Option (List Char × List UInt8)
  | 0, bs => some ([], bs)
  | count + 1, bs =>
    match decodeNat bs with
    | none => none
    | some (cp, bs1) =>
      if Nat.isValidChar cp then
        match decodeChars count bs1 with
        | some (cs, bs2) => some (Char.ofNat cp :: cs, bs2)
        | none => none
      else
        none

def encodeString (s : String) : List UInt8 :=
  let cs := s.toList
  encodeNat cs.length ++ encodeChars cs

def decodeString (bs : List UInt8) : Option (String × List UInt8) :=
  match decodeNat bs with
  | none => none
  | some (len, bs1) =>
    match decodeChars len bs1 with
    | some (cs, bs2) => some (String.ofList cs, bs2)
    | none => none

def encodeLimits (lim : Limits) : List UInt8 :=
  encodeNat lim.maxPerRequest ++
  encodeNat lim.maxPerWindow ++
  encodeNat lim.windowBlocks ++
  encodeNat lim.maxLifetime

def decodeLimits (bs : List UInt8) : Option (Limits × List UInt8) :=
  match decodeNat bs with
  | none => none
  | some (perReq, bs1) =>
    match decodeNat bs1 with
    | none => none
    | some (perWin, bs2) =>
      match decodeNat bs2 with
      | none => none
      | some (winBlocks, bs3) =>
        match decodeNat bs3 with
        | none => none
        | some (life, bs4) =>
          some ({ maxPerRequest := perReq
                , maxPerWindow := perWin
                , windowBlocks := winBlocks
                , maxLifetime := life }, bs4)

def encodeRequest (req : Request) : List UInt8 :=
  encodeNat req.amount ++ encodeNat req.block ++ encodeString req.recipient

def decodeRequest (bs : List UInt8) : Option (Request × List UInt8) :=
  match decodeNat bs with
  | none => none
  | some (amt, bs1) =>
    match decodeNat bs1 with
    | none => none
    | some (blk, bs2) =>
      match decodeString bs2 with
      | none => none
      | some (rcpt, bs3) =>
        some ({ amount := amt, block := blk, recipient := rcpt }, bs3)

def encodeSpendItems : List Spend → List UInt8
  | [] => []
  | s :: ss => encodeNat s.block ++ encodeNat s.amount ++ encodeSpendItems ss

def decodeSpendItems : Nat → List UInt8 → Option (List Spend × List UInt8)
  | 0, bs => some ([], bs)
  | count + 1, bs =>
    match decodeNat bs with
    | none => none
    | some (blk, bs1) =>
      match decodeNat bs1 with
      | none => none
      | some (amt, bs2) =>
        match decodeSpendItems count bs2 with
        | none => none
        | some (ss, bs3) => some ({ block := blk, amount := amt } :: ss, bs3)

def encodeLedger (l : Ledger) : List UInt8 :=
  encodeNat l.lastBlock ++
  encodeNat l.recent.length ++
  encodeSpendItems l.recent ++
  encodeNat l.lifetimeSpent

def decodeLedger (bs : List UInt8) : Option (Ledger × List UInt8) :=
  match decodeNat bs with
  | none => none
  | some (lastBlk, bs1) =>
    match decodeNat bs1 with
    | none => none
    | some (cnt, bs2) =>
      match decodeSpendItems cnt bs2 with
      | none => none
      | some (recSpends, bs3) =>
        match decodeNat bs3 with
        | none => none
        | some (lifeSpent, bs4) =>
          some ({ lastBlock := lastBlk, recent := recSpends, lifetimeSpent := lifeSpent }, bs4)

def encodeRefusal : Refusal → List UInt8
  | .zeroAmount => [0]
  | .blockMovedBackward => [1]
  | .exceedsPerRequest => [2]
  | .exceedsWindow => [3]
  | .exceedsLifetime => [4]

def decodeRefusal : List UInt8 → Option (Refusal × List UInt8)
  | 0 :: rest => some (.zeroAmount, rest)
  | 1 :: rest => some (.blockMovedBackward, rest)
  | 2 :: rest => some (.exceedsPerRequest, rest)
  | 3 :: rest => some (.exceedsWindow, rest)
  | 4 :: rest => some (.exceedsLifetime, rest)
  | _ => none

-- #region wire_codec
/-- Serialize a `WireReq` into a deterministic binary payload. -/
def encodeReqList : WireReq → List UInt8
  | .ping => [1]
  | .status => [2]
  | .configure vaultName lim => 3 :: (encodeString vaultName ++ encodeLimits lim)
  | .approve req => 4 :: encodeRequest req

def encodeReq (req : WireReq) : ByteArray :=
  ByteArray.mk (encodeReqList req).toArray

/-- Parse a `WireReq`, rejecting trailing bytes or unknown tags. -/
def decodeReqList : List UInt8 → Option WireReq
  | [1] => some .ping
  | [2] => some .status
  | 3 :: rest =>
    match decodeString rest with
    | none => none
    | some (vaultName, rest1) =>
      match decodeLimits rest1 with
      | some (lim, []) => some (.configure vaultName lim)
      | _ => none
  | 4 :: rest =>
    match decodeRequest rest with
    | some (req, []) => some (.approve req)
    | _ => none
  | _ => none

def decodeReq (raw : ByteArray) : Option WireReq :=
  decodeReqList raw.data.toList

/-- Serialize a `WireResp` into a deterministic binary payload. -/
def encodeRespList : WireResp → List UInt8
  | .pong => [17]
  | .state cfg name lim l =>
    18 :: (encodeBool cfg ++ encodeString name ++ encodeLimits lim ++ encodeLedger l)
  | .approved l tag =>
    19 :: (encodeLedger l ++ encodeNat tag)
  | .refused why l =>
    20 :: (encodeRefusal why ++ encodeLedger l)
  | .unconfigured => [21]
  | .badRequest detail =>
    22 :: encodeString detail
  | .alreadyConfigured => [23]

def encodeResp (resp : WireResp) : ByteArray :=
  ByteArray.mk (encodeRespList resp).toArray

/-- Parse a `WireResp`, rejecting trailing bytes or unknown tags. -/
def decodeRespList : List UInt8 → Option WireResp
  | [17] => some .pong
  | 18 :: rest =>
    match decodeBool rest with
    | none => none
    | some (cfg, rest1) =>
      match decodeString rest1 with
      | none => none
      | some (name, rest2) =>
        match decodeLimits rest2 with
        | none => none
        | some (lim, rest3) =>
          match decodeLedger rest3 with
          | some (l, []) => some (.state cfg name lim l)
          | _ => none
  | 19 :: rest =>
    match decodeLedger rest with
    | none => none
    | some (l, rest1) =>
      match decodeNat rest1 with
      | some (tag, []) => some (.approved l tag)
      | _ => none
  | 20 :: rest =>
    match decodeRefusal rest with
    | none => none
    | some (why, rest1) =>
      match decodeLedger rest1 with
      | some (l, []) => some (.refused why l)
      | _ => none
  | [21] => some .unconfigured
  | 22 :: rest =>
    match decodeString rest with
    | some (detail, []) => some (.badRequest detail)
    | _ => none
  | [23] => some .alreadyConfigured
  | _ => none

def decodeResp (raw : ByteArray) : Option WireResp :=
  decodeRespList raw.data.toList
-- #endregion wire_codec

/-! ## Approval MAC stub (Part II; replaced by constant-time Ed25519 in Part IV) -/

def mix64 (h x : UInt64) : UInt64 :=
  let z := (h ^^^ (x + 0x9e3779b97f4a7c15)) * 0xbf58476d1ce4e5b9
  let z := (z ^^^ (z >>> 27)) * 0x94d049bb133111eb
  z ^^^ (z >>> 31)

/-- Deterministic keyed tag binding the vault, limits, request, and post-approval ledger totals. -/
def signApproval (keySeed : Nat) (vaultName : String) (lim : Limits) (req : Request)
    (next : Ledger) : Nat :=
  let h0 : UInt64 := UInt64.ofNat keySeed
  let h1 := vaultName.toList.foldl (fun acc c => mix64 acc (UInt64.ofNat c.toNat)) h0
  let h2 := mix64 (mix64 (mix64 (mix64 h1
    (UInt64.ofNat lim.maxPerRequest))
    (UInt64.ofNat lim.maxPerWindow))
    (UInt64.ofNat lim.windowBlocks))
    (UInt64.ofNat lim.maxLifetime)
  let h3 := req.recipient.toList.foldl (fun acc c => mix64 acc (UInt64.ofNat c.toNat))
    (mix64 (mix64 h2 (UInt64.ofNat req.amount)) (UInt64.ofNat req.block))
  let h4 := mix64 (mix64 h3 (UInt64.ofNat next.lastBlock)) (UInt64.ofNat next.lifetimeSpent)
  h4.toNat

/-- Human-readable short hex representation of an approval tag for the UI audit trail. -/
def formatAuthTag (tag : Nat) : String :=
  let digits : Array Char :=
    #['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  let w := UInt64.ofNat tag
  let chars := (List.range 16).map fun i =>
    let shift := UInt64.ofNat ((15 - i) * 4)
    let nib := ((w >>> shift) &&& 15).toNat
    digits[nib]?.getD '0'
  "mac-" ++ String.ofList chars

-- #region handle_bytes
/-- Pure message handler on `CosignerState`. The first `configure` fixes the vault's limits for
the life of the co-signer; every later one is refused. Unconfigured vaults, refused spends, and
`configure` itself never alter the ledger. -/
def handleReq (st : CosignerState) : WireReq → CosignerState × WireResp
  | .ping => (st, .pong)
  | .status => (st, .state st.configured st.vaultName st.limits st.ledger)
  | .configure vaultName lim =>
    if st.configured then
      (st, .alreadyConfigured)
    else
      let next : CosignerState :=
        { st with configured := true, vaultName := vaultName, limits := lim }
      (next, .state true vaultName lim st.ledger)
  | .approve req =>
    if !st.configured then
      (st, .unconfigured)
    else
      match step st.limits st.ledger req with
      | .approved nextLedger =>
        let tag := signApproval st.keySeed st.vaultName st.limits req nextLedger
        ({ st with ledger := nextLedger }, .approved nextLedger tag)
      | .refused why =>
        (st, .refused why st.ledger)

/-- Pure `ByteArray → ByteArray` boundary run by both `vouch-cosigner` (TCP) and `silo-os` (vsock). -/
def handleBytes (st : CosignerState) (raw : ByteArray) : CosignerState × ByteArray :=
  match decodeReq raw with
  | none => (st, encodeResp (.badRequest "malformed wire request"))
  | some req =>
    let (st', resp) := handleReq st req
    (st', encodeResp resp)
-- #endregion handle_bytes

-- #region wire_approvals
/-- The spends the co-signer answers with `approved` while handling `cmds` from `st`, oldest
first. This is what leaves the co-signer, whatever mix of commands a client sends. -/
def wireApprovals (st : CosignerState) : List WireReq → List Spend
  | [] => []
  | cmd :: rest =>
    match cmd, handleReq st cmd with
    | .approve req, (st', .approved _ _) => ⟨req.block, req.amount⟩ :: wireApprovals st' rest
    | _, (st', _) => wireApprovals st' rest

/-- The same, one layer further out: the spends whose reply bytes say `approved` while the
co-signer handles the raw frames `raws` from `st`. -/
def bytesApprovals (st : CosignerState) : List ByteArray → List Spend
  | [] => []
  | raw :: rest =>
    match decodeReq raw, handleBytes st raw with
    | some (.approve req), (st', out) =>
      match decodeResp out with
      | some (.approved _ _) => ⟨req.block, req.amount⟩ :: bytesApprovals st' rest
      | _ => bytesApprovals st' rest
    | _, (st', _) => bytesApprovals st' rest

/-- The limits carried by the first `configure` in `cmds`, if there is one. -/
def firstConfigured : List WireReq → Option Limits
  | [] => none
  | .configure _ lim :: _ => some lim
  | _ :: rest => firstConfigured rest
-- #endregion wire_approvals

/-! ## 4-byte big-endian stream framing for TCP / vsock transports -/

def maxFrameBytes : Nat := 1048576

def framePacket (payload : ByteArray) : ByteArray :=
  let n := payload.size
  let hdr := ByteArray.mk #[
    ((n >>> 24) &&& 255).toUInt8,
    ((n >>> 16) &&& 255).toUInt8,
    ((n >>> 8) &&& 255).toUInt8,
    (n &&& 255).toUInt8
  ]
  hdr ++ payload

def unframePacket (buf : ByteArray) : Except String (Option (ByteArray × ByteArray)) :=
  if buf.size < 4 then
    .ok none
  else
    let b0 := (buf.get! 0).toNat
    let b1 := (buf.get! 1).toNat
    let b2 := (buf.get! 2).toNat
    let b3 := (buf.get! 3).toNat
    let len := (b0 <<< 24) ||| (b1 <<< 16) ||| (b2 <<< 8) ||| b3
    if len > maxFrameBytes then
      .error s!"wire frame exceeds {maxFrameBytes} bytes ({len})"
    else if buf.size < 4 + len then
      .ok none
    else
      .ok (some (buf.extract 4 (4 + len), buf.extract (4 + len) buf.size))

/-- Human-readable English explanation of a policy `Refusal`. -/
def Refusal.describe : Refusal → String
  | .zeroAmount => "Refused: spend amount must be greater than zero"
  | .blockMovedBackward => "Refused: block height moved backward"
  | .exceedsPerRequest => "Refused: exceeds max per spend"
  | .exceedsWindow => "Refused: exceeds rolling window cap"
  | .exceedsLifetime => "Refused: exceeds lifetime vault cap"

end VouchCore
