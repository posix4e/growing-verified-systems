import Vouch
import VouchOracle
import VouchApp.App

/-! # Vouch.Test: Pretty tests that double as the living specification (`SPEC.md`) -/

namespace Vouch.Test

structure Rule where
  description : String
  check : Except String Unit := .ok ()
  /-- What the runner checks; a rule about effects (`VouchApp.perform`) gives this instead of `check`. -/
  run : IO (Except String Unit) := pure check

structure Section where
  title : String
  intro : String
  rules : List Rule

def assert (cond : Bool) (msg : String) : Except String Unit :=
  if cond then .ok () else .error msg

def assertEq [BEq α] [Repr α] (label : String) (got expected : α) : Except String Unit :=
  if got == expected then
    .ok ()
  else
    .error s!"{label}: expected {repr expected}, got {repr got}"

def defaultLimits : Limits :=
  { maxPerRequest := 100
  , maxPerWindow := 250
  , windowBlocks := 10
  , maxLifetime := 500 }

def req (amount block : Nat) (recipient : String := "alice") : Request :=
  { amount, block, recipient }

/-- Run `VouchApp.perform cmd` against effects whose every capability answers `reply`, and return the
capabilities it asked for and the host messages it posted (waiting up to `timeoutMs` for the first). -/
def performWith (cmd : VouchApp.Cmd) (reply : Lean.Json) (timeoutMs : Nat := 5000) :
    IO (List String × List VouchApp.Host) := do
  let asked ← IO.mkRef ([] : List String)
  let posted ← IO.mkRef ([] : List VouchApp.Host)
  let fx : LeanNative.Native.Effects VouchApp.Host :=
    { post := fun h => posted.modify (· ++ [h])
      cap := fun name _ k => do asked.modify (· ++ [name]); posted.modify (· ++ [k reply])
      ask := fun name _ => do asked.modify (· ++ [name]); return Task.pure reply }
  VouchApp.perform cmd fx
  let deadline := (← IO.monoMsNow) + timeoutMs
  while (← posted.get).isEmpty && (← IO.monoMsNow) < deadline do
    IO.sleep 5
  return (← asked.get, ← posted.get)

/-- `VouchApp.perform (.authenticate …)` asks only for `auth` and, given `reply`, posts exactly `expected`. -/
def authAnswers (reply : Lean.Json) (expected : VouchApp.Host) : IO (Except String Unit) := do
  let (asked, posted) ← performWith (.authenticate (req 50 10)) reply
  return do
    assertEq "capabilities asked" asked ["auth"]
    assertEq "host messages posted" posted [expected]

/-- Check that `wrapEffectsForSimWhen true` respects `"build"`'s `debug` flag: Release (`false`)
forwards `auth` to the real capability; Debug (`true`) answers with the simulator override. -/
def simAuthRespectsBuild (isDebug : Bool) (authReply : Lean.Json) (expected : VouchApp.Host)
    (expectAuthCapCalled : Bool) : IO (Except String Unit) := do
  let asked ← IO.mkRef ([] : List String)
  let posted ← IO.mkRef ([] : List VouchApp.Host)
  let baseFx : LeanNative.Native.Effects VouchApp.Host :=
    { post := fun h => posted.modify (· ++ [h])
      cap := fun name _ k => do asked.modify (· ++ [name]); posted.modify (· ++ [k authReply])
      ask := fun name _ => do
        asked.modify (· ++ [name])
        if name == "build" then
          return Task.pure (Lean.Json.mkObj [("debug", isDebug)])
        else
          return Task.pure authReply }
  let fx := VouchApp.wrapEffectsForSimWhen true baseFx
  VouchApp.perform (.authenticate (req 50 10)) fx
  let deadline := (← IO.monoMsNow) + 5000
  while (← posted.get).isEmpty && (← IO.monoMsNow) < deadline do
    IO.sleep 5
  let askedCaps ← asked.get
  let postedMsgs ← posted.get
  return do
    assertEq "host messages posted" postedMsgs [expected]
    assertEq "real auth capability called" (askedCaps.contains "auth") expectAuthCapCalled

/-- Repeat a byte `n` times into a `ByteArray`. -/
def repeatByte (b : UInt8) (n : Nat) : ByteArray :=
  ByteArray.mk (Array.replicate n b)

/-- Verify both `VouchCore.hmacSha256` and `VouchOracle.oracleHmacSha256` match an RFC 4231 vector. -/
def checkRfc4231 (label : String) (key msg : ByteArray) (expectedHex : String) : Except String Unit := do
  let coreHex := VouchCore.bytesToHex (VouchCore.hmacSha256 key msg)
  let oracleHex := VouchCore.bytesToHex (VouchOracle.oracleHmacSha256 key msg)
  assertEq s!"{label} (VouchCore)" coreHex expectedHex
  assertEq s!"{label} (VouchOracle)" oracleHex expectedHex

/-- Send wire commands to the co-signer one after another, collecting every spend it answers
with `approved`. -/
def sendAll (st : VouchCore.CosignerState) (cmds : List VouchCore.WireReq) :
    VouchCore.CosignerState × List Spend :=
  cmds.foldl (init := (st, [])) fun (st, out) cmd =>
    match cmd, VouchCore.handleReq st cmd with
    | .approve r, (st', .approved _ _) => (st', out ++ [{ block := r.block, amount := r.amount }])
    | _, (st', _) => (st', out)

-- A function, not a constant: a constant is computed once when the module is initialized, so every pure rule
-- below would have run before `main`, where LeanCov counts nothing (measured: 3 branches reached, not 37).
def sections (_ : Unit) : List Section :=
  [ { title := "Approvals and ledger updates"
      intro := "Requests within every bound are approved and recorded."
      rules :=
        [ { description := "approves a request within all bounds and records its spend"
            check := do
              match step defaultLimits {} (req 60 100) with
              | .approved next =>
                assertEq "lastBlock" next.lastBlock 100
                assertEq "windowSpent" (windowSpent defaultLimits next 100) 60
                assertEq "lifetimeSpent" next.lifetimeSpent 60
              | .refused why => throw s!"unexpected refusal: {repr why}" }
        , { description := "accumulates multiple requests inside the same rolling window"
            check := do
              let final := run defaultLimits {} [req 100 10, req 100 19 "bob"]
              assertEq "windowSpent" (windowSpent defaultLimits final 19) 200
              assertEq "lifetimeSpent" final.lifetimeSpent 200 }
        , { description := "approves a request that lands exactly on the window cap"
            check := do
              let l := run defaultLimits {} [req 100 10, req 100 11]
              assertEq "approved spends" (approvals defaultLimits l [req 50 12])
                [{ block := 12, amount := 50 }] } ] }
  , { title := "Policy refusals"
      intro := "Any violated rule refuses the request and leaves the ledger untouched."
      rules :=
        [ { description := "refuses a zero-amount request and leaves the ledger unchanged"
            check := do
              let start := run defaultLimits {} [req 40 10]
              assertEq "decision" (step defaultLimits start (req 0 10)) (.refused .zeroAmount)
              assertEq "applied ledger" (apply defaultLimits start (req 0 10)) start }
        , { description := "refuses a request exceeding the per-request cap"
            check := do
              assertEq "decision" (step defaultLimits {} (req 101 10)) (.refused .exceedsPerRequest) }
        , { description := "refuses a request whose cumulative total exceeds the window cap"
            check := do
              let l1 := run defaultLimits {} [req 100 10, req 100 12 "bob"]
              assertEq "decision" (step defaultLimits l1 (req 60 19 "carol")) (.refused .exceedsWindow)
              assertEq "windowSpent" (windowSpent defaultLimits l1 19) 200 }
        , { description := "refuses a block height below the last approved one, even inside the window"
            check := do
              let start := run defaultLimits {} [req 10 10, req 10 19]
              assertEq "decision" (step defaultLimits start (req 10 18)) (.refused .blockMovedBackward) } ] }
  , { title := "Rolling window and lifetime cap"
      intro := "Each spend counts against the window for windowBlocks blocks, then expires; the lifetime ceiling never resets."
      rules :=
        [ { description := "frees budget once a spend is windowBlocks blocks old"
            check := do
              let l1 := run defaultLimits {} [req 100 10, req 100 12 "bob"]
              match step defaultLimits l1 (req 90 20 "carol") with
              | .approved l2 =>
                assertEq "windowSpent" (windowSpent defaultLimits l2 20) 190
                assertEq "lifetimeSpent" l2.lifetimeSpent 290
              | .refused why => throw s!"unexpected refusal: {repr why}" }
        , { description := "refuses a burst straddling a window boundary"
            check := do
              let burst := [req 100 10, req 100 19, req 50 19, req 100 20, req 100 20, req 50 20]
              assertEq "approved total" (total (approvals defaultLimits {} burst)) 350
              let l := run defaultLimits {} burst
              assertEq "decision" (step defaultLimits l (req 50 20)) (.refused .exceedsWindow) }
        , { description := "never expires spends when windowBlocks is zero"
            check := do
              let lim := { defaultLimits with windowBlocks := 0 }
              let l := run lim {} [req 100 1, req 100 100, req 50 10000]
              assertEq "decision" (step lim l (req 1 1000000)) (.refused .exceedsWindow) }
        , { description := "still enforces the lifetime cap across many windows"
            check := do
              let l := run defaultLimits {}
                [req 100 10, req 100 11, req 100 30, req 100 31, req 80 50]
              assertEq "lifetimeSpent before refusal" l.lifetimeSpent 480
              assertEq "decision" (step defaultLimits l (req 30 70)) (.refused .exceedsLifetime) } ] }
  , { title := "App session"
      intro := "What the app does with a Face ID answer, from the shell's reply through `VouchApp.perform` to the model, outside the journeys (which cannot make Face ID fail on the Simulator)."
      rules :=
        [ { description := "a cancelled Face ID returns to idle, asks the co-signer nothing, and records no spend"
            check := do
              let ready := VouchApp.update (.host (.vaultConfigured "Alice Vault" defaultLimits))
                (VouchApp.update .createVault {})
              let asked := VouchApp.update .requestBiometricApproval
                (VouchApp.update (.setBlock "10") (VouchApp.update (.setAmount "50") ready))
              Vouch.Test.assert (asked.phase matches .awaitingBiometric _) "the spend did not wait for Face ID"
              assertEq "commands on a cancelled Face ID" (VouchApp.cmds (.host .biometricFailed) asked) []
              let cancelled := VouchApp.update (.host .biometricFailed) asked
              assertEq "status" cancelled.status "Face ID cancelled"
              Vouch.Test.assert (cancelled.phase == .idle) "the app did not return to idle"
              assertEq "approved spends" cancelled.approvedSpends.length 0
              assertEq "lifetime spent" cancelled.localLedger.lifetimeSpent 0 }
        , { description := "the effect runner turns a cancelled Face ID answer from the shell into biometricFailed"
            run := authAnswers
              (Lean.Json.mkObj [("ok", false), ("error", "Canceled by user."), ("name", "userCancel"), ("code", Lean.toJson (-2 : Int))])
              .biometricFailed }
        , { description := "the effect runner turns a failed Face ID answer from the shell into biometricFailed"
            run := authAnswers
              (Lean.Json.mkObj [("ok", false), ("error", "Authentication failed."), ("name", "authenticationFailed"), ("code", Lean.toJson (-1 : Int))])
              .biometricFailed }
        , { description := "the effect runner turns a successful Face ID answer from the shell into biometricSucceeded"
            run := authAnswers (Lean.Json.mkObj [("ok", true)]) .biometricSucceeded }
        , { description := "VOUCH_SIM_E2E_AUTH is ignored on Release builds (build.debug = false) and forwards auth to the real shell"
            run := simAuthRespectsBuild false
              (Lean.Json.mkObj [("ok", false), ("error", "Canceled by user."), ("name", "userCancel")])
              .biometricFailed true }
        , { description := "VOUCH_SIM_E2E_AUTH answers auth on Debug simulator builds (build.debug = true)"
            run := simAuthRespectsBuild true
              (Lean.Json.mkObj [("ok", false), ("error", "Canceled by user."), ("name", "userCancel")])
              .biometricSucceeded false }
        , { description := "the app verifies the co-signer's HMAC-SHA256 approval tag and rejects a tampered tag"
            check := do
              let ready := VouchApp.update (.host (.vaultConfigured "Alice Vault" defaultLimits))
                (VouchApp.update .createVault {})
              let r := req 60 100 "bc1q-bob"
              let awaiting := VouchApp.update (.host .biometricSucceeded)
                (VouchApp.update .requestBiometricApproval
                  (VouchApp.update (.setBlock "100")
                    (VouchApp.update (.setAmount "60")
                      (VouchApp.update (.setRecipient "bc1q-bob") ready))))
              match step defaultLimits {} r with
              | .refused why => throw s!"unexpected refusal: {repr why}"
              | .approved nextLedger =>
                let validTag := VouchCore.signApproval ready.macKey "Alice Vault" defaultLimits r nextLedger
                let forged := VouchApp.update (.host (.cosignerApproved nextLedger (validTag + 1))) awaiting
                assertEq "forged cosignerStatus" forged.cosignerStatus "MAC mismatch"
                assertEq "forged status" forged.status "Security alert: co-signer MAC verification failed"
                assertEq "forged approvedSpends" forged.approvedSpends.length 0
                assertEq "forged lifetimeSpent" forged.localLedger.lifetimeSpent 0
                let accepted := VouchApp.update (.host (.cosignerApproved nextLedger validTag)) awaiting
                assertEq "accepted approvedSpends" accepted.approvedSpends.length 1
                assertEq "accepted lifetimeSpent" accepted.localLedger.lifetimeSpent 60 }
        , { description := "unparseable vault limits such as '1,000' are rejected instead of falling back to defaults"
            check := do
              let badDraft := VouchApp.update (.setMaxPerRequest "1,000") {}
              assertEq "commands for bad limit" (VouchApp.cmds .createVault badDraft) []
              let after := VouchApp.update .createVault badDraft
              assertEq "phase stays idle" after.phase .idle
              assertEq "status reports invalid limit" after.status "Invalid spending limit: enter whole numbers only" }
        , { description := "unparseable spend inputs such as '1,000' are rejected instead of turning into zero"
            check := do
              let ready := VouchApp.update (.host (.vaultConfigured "Alice Vault" defaultLimits))
                (VouchApp.update .createVault {})
              let badSpend := VouchApp.update (.setAmount "1,000") ready
              assertEq "commands for bad spend" (VouchApp.cmds .requestBiometricApproval badSpend) []
              let after := VouchApp.update .requestBiometricApproval badSpend
              assertEq "phase stays idle" after.phase .idle
              assertEq "status reports invalid spend" after.status "Invalid spend input: enter whole numbers only" } ] }
  , { title := "HMAC-SHA256 approval tags and canonical wire encoding"
      intro := "Approval tags are real RFC 2104 HMAC-SHA256 digests over full non-truncated inputs, and LEB128 decoding rejects overlong encodings."
      rules :=
        [ { description := "matches RFC 4231 Test Case 1 (20-byte key 0x0b, 'Hi There') in both VouchCore and VouchOracle"
            check := checkRfc4231 "RFC 4231 TC1" (repeatByte 0x0b 20) "Hi There".toUTF8
              "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7" }
        , { description := "matches RFC 4231 Test Case 2 ('Jefe', 'what do ya want for nothing?') in both VouchCore and VouchOracle"
            check := checkRfc4231 "RFC 4231 TC2" "Jefe".toUTF8 "what do ya want for nothing?".toUTF8
              "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843" }
        , { description := "matches RFC 4231 Test Case 3 (20x0xaa key, 50x0xdd data) in both VouchCore and VouchOracle"
            check := checkRfc4231 "RFC 4231 TC3" (repeatByte 0xaa 20) (repeatByte 0xdd 50)
              "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe" }
        , { description := "matches RFC 4231 Test Case 4 (0x01..0x19 key, 50x0xcd data) in both VouchCore and VouchOracle"
            check := do
              let key := ByteArray.mk ((List.range 25).map fun i => (i + 1).toUInt8).toArray
              checkRfc4231 "RFC 4231 TC4" key (repeatByte 0xcd 50)
                "82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b" }
        , { description := "matches RFC 4231 Test Case 6 (131-byte key > SHA-256 block size) in both VouchCore and VouchOracle"
            check := checkRfc4231 "RFC 4231 TC6" (repeatByte 0xaa 131)
              "Test Using Larger Than Block-Size Key - Hash Key First".toUTF8
              "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54" }
        , { description := "matches RFC 4231 Test Case 7 (131-byte key and >64-byte message) in both VouchCore and VouchOracle"
            check := checkRfc4231 "RFC 4231 TC7" (repeatByte 0xaa 131)
              "This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm.".toUTF8
              "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2" }
        , { description := "signApproval does not truncate amounts at 64 bits (5 vs 5 + 2^64 produce distinct tags)"
            check := do
              let big := (1 <<< 64) + 5
              let limBig : Limits :=
                { maxPerRequest := big, maxPerWindow := big, windowBlocks := 10, maxLifetime := big }
              let rSmall := req 5 10 "alice"
              let rBig := req big 10 "alice"
              let lSmall := apply limBig {} rSmall
              let lBig := apply limBig {} rBig
              let tSmall := VouchCore.signApproval VouchCore.defaultMacKey "vault" limBig rSmall lSmall
              let tBig := VouchCore.signApproval VouchCore.defaultMacKey "vault" limBig rBig lBig
              Vouch.Test.assert (tSmall != tBig) "5 and 5 + 2^64 collided in signApproval"
              let tOtherKey := VouchCore.signApproval "other-key".toUTF8.data.toList "vault" limBig rSmall lSmall
              Vouch.Test.assert (tSmall != tOtherKey) "changing macKey did not change signApproval"
              assertEq "formatted tag length (mac- + 64 hex)" (VouchCore.formatAuthTag tSmall).length 68 }
        , { description := "canonical LEB128 rejects overlong encodings (0x80 0x00) in both VouchCore and VouchOracle"
            check := do
              assertEq "VouchCore decodeNat [0x80, 0x00]" (VouchCore.decodeNat [0x80, 0x00]) none
              assertEq "VouchOracle takeVarNat #[0x80, 0x00]" (VouchOracle.takeVarNat #[0x80, 0x00] 0) none
              let overlongApprove := ByteArray.mk #[4, 0x85, 0x00, 10, 0]
              assertEq "VouchCore decodeReq overlong" (VouchCore.decodeReq overlongApprove) none
              let (_, coreOut) := VouchCore.handleBytes {} overlongApprove
              let (_, oracleOut) := VouchOracle.oracleHandleBytes {} overlongApprove
              assertEq "VouchCore and VouchOracle agree on overlong LEB128" coreOut.data.toList oracleOut.data.toList } ] }
  , { title := "Co-signer wire commands"
      intro := "The caps hold over every command a connected client can send, `configure` included."
      rules :=
        [ { description := "refuses a spend past the lifetime cap even after the client sends configure again"
            check := do
              let lim : Limits :=
                { maxPerRequest := 100, maxPerWindow := 100, windowBlocks := 10, maxLifetime := 100 }
              let (st, spent) := sendAll {} [.configure "vault" lim, .approve (req 100 10)]
              assertEq "spent up to the cap" spent [{ block := 10, amount := 100 }]
              let (_, again) := sendAll st [.configure "vault" lim, .approve (req 100 10)]
              assertEq "spends approved after the second configure" again [] }
        , { description := "answers a second configure with an explicit refusal and keeps the first limits and the ledger"
            check := do
              let (st, _) := sendAll {} [.configure "vault" defaultLimits, .approve (req 60 100)]
              let loose : Limits :=
                { maxPerRequest := 1000000, maxPerWindow := 1000000, windowBlocks := 1, maxLifetime := 1000000 }
              let (st', reply) := VouchCore.handleReq st (.configure "takeover" loose)
              assertEq "reply" reply .alreadyConfigured
              assertEq "state" st' st
              assertEq "limits" st'.limits defaultLimits
              assertEq "lifetimeSpent" st'.ledger.lifetimeSpent 60 }
        , { description := "approves nothing before the first configure"
            check := do
              let (_, spent) := sendAll {} [.approve (req 10 1), .status, .approve (req 10 2)]
              assertEq "approved spends" spent [] } ] } ]

def runAll : IO (Nat × Nat × List String) := do
  let mut total := 0
  let mut passed := 0
  let mut failures : List String := []
  let mut lines : List String :=
    [ "# Vouch, as its tests say"
    , ""
    , "Generated directly from `vouch-test --spec`. Every bullet is a checked rule against `Vouch.Policy`, `VouchCore.Wire`, or `VouchApp`."
    , "" ]
  for sec in sections () do
    lines := lines ++ [s!"## {sec.title}", "", sec.intro, ""]
    for rule in sec.rules do
      total := total + 1
      match ← rule.run with
      | .ok () =>
        passed := passed + 1
        lines := lines ++ [s!"- ✓ {rule.description}"]
      | .error err =>
        lines := lines ++ [s!"- ✗ {rule.description} (`{err}`)"]
        failures := failures ++ [s!"{sec.title} :: {rule.description} -> {err}"]
    lines := lines ++ [""]
  pure (passed, total, lines ++ failures)

end Vouch.Test

def main (args : List String) : IO UInt32 := do
  let (passed, total, output) ← Vouch.Test.runAll
  let specMode := args.contains "--spec"
  let specLines := output.take (output.length - (total - passed))
  let failures := output.drop (output.length - (total - passed))
  if specMode then
    for line in specLines do
      IO.println line
    if failures.isEmpty then
      return 0
    else
      for f in failures do
        IO.eprintln s!"FAIL: {f}"
      return 1
  else
    IO.println s!"vouch-test: {passed}/{total} rules passed"
    for f in failures do
      IO.eprintln s!"FAIL: {f}"
    return if failures.isEmpty then 0 else 1
