# Chapter 4: The Walking Skeleton

If you hand a coding agent a blank repository and ask it to build a co-signing Bitcoin vault, it will start from the inside out almost every time. Within ten minutes you will have two thousand lines of neatly formatted helper modules, an in-memory mock co-signer wired directly into the UI state machine, an HTTP JSON wrapper pulling in three serialization packages, and thirty unit tests asserting that a mock returns what the mock was told to return. Every check in the editor will be green. None of the hard boundaries will exist yet.

Two weeks later, when you finally try to run the real iOS shell over a real socket against a separate co-signer process—or worse, when you try to lift that co-signer out of POSIX and boot it inside an enclave unikernel—you discover that UI types leaked into the wire protocol, async callbacks can fire out of order and bypass Face ID, and the "temporary" in-memory stub quietly became load-bearing architecture.

In *Growing Object-Oriented Software, Guided by Tests*, Freeman and Pryce borrowed Alistair Cockburn's cure for inside-out drift: **the walking skeleton**. Before you build a feature catalog, you build the thinnest possible end-to-end slice that crosses every real architectural boundary—real UI shell, real network framing, real external server process, and real automated build—driven from the outside in by a failing acceptance test.

When writing code is cheap and verification is scarce, a walking skeleton carries even more weight. On day one, we don't just prove that an app and a server can compile and exchange "hello world." We wire **all three verification loops** onto that thin vertical slice before the codebase has a chance to accumulate shortcuts:

1. **Outer loop:** A failing hybrid English `LeanNative` Journey that launches `VouchApp`, configures a real external `vouch-cosigner` OS process over TCP, authenticates a spend behind Face ID, checks the rendered rolling-window and lifetime budgets by their visible English labels, and emits `SPEC.md` when it turns green.
2. **Middle loop:** Strict TCB seam scripts (`scripts/check-core`, `check-no-swift`), machine-checked wire round-trip proofs (`VouchCore/WireProofs.lean`), and `LeanNative.Spec` / `CmdSpec` UI invariants (`VouchApp/Spec.lean`) proving no spend command is emitted unless the app received the `biometricSucceeded` host message for that exact pending request—all guarded by `#assert_all_axioms` and `negative/check.sh`.
3. **Inner loop:** A second reference implementation (`VouchOracle`) hammered against `VouchCore`'s policy engine and wire parser across thousands of fuzzed multi-window bursts and malformed byte slices (`vouch-fuzz`).

Once those bones stand up and talk to each other on day one, every later chapter in Parts II through IV becomes an incremental tightening of an already-working, already-verified system rather than a "big bang" integration rewrite.

---

## Five Seams in One Workspace

Before writing feature code, we carve `code/vouch/` into five explicit seams inside a single `lake` workspace. Putting everything in one workspace means refactoring a type in `VouchCore` immediately re-checks the wire proofs, the server binary, the iOS app, the UI proofs, the differential fuzzer, and the end-to-end journeys in one `lake build`. Keeping the five seams strictly separated means the code destined for a hardware enclave in Part III never touches a UI widget or a POSIX socket.

```text
code/vouch/
├── VouchCore/        Pure policy + ByteArray → ByteArray wire codec & proofs
│                     (Zero IO, zero sockets, zero LeanNative imports)
├── VouchCosigner/    50-line localhost TCP wrapper around VouchCore.handleBytes
│                     (Deleted in Part III when VouchCore boots on silo-os vsock)
├── VouchApp/         Pure-Lean LeanNative iOS/Mac app + Spec/CmdSpec UI proofs
│                     (Visible-English VoiceOver labels; auth + keychain manifest; 0 Swift)
├── VouchOracle/      Second, unpruned-history & wire oracle
│                     (Shares zero imports or helpers with VouchCore; feeds vouch-fuzz)
└── VouchJourneys/    Outside-in hybrid English journeys spawning real vouch-cosigner
                      (Runs headless via --wire, on iOS Simulator, and emits SPEC.md)
```

Each seam has an architectural promise enforced mechanically rather than by code-review politeness:

| Seam | What It Owns | What It Must Never Touch | How the Build Enforces It |
|---|---|---|---|
| **`VouchCore`** | `Limits`, `Ledger`, `step`, `approvals`, `Safe`, `WireReq`/`WireResp`, `handleBytes`, round-trip proofs | Any import outside `Init` and the core itself, `IO` in any form, `unsafe`, `extern`, `implemented_by`, `partial` | `scripts/check-core` + `#assert_all_axioms` |
| **`VouchCosigner`** | Ephemeral/localhost TCP socket framing (`vouch-cosigner`) | Policy branches of its own; any state transition outside `handleBytes` | 50-line wrapper exercised end-to-end by `vouch-journeys`; `VouchCosigner/Gate.lean` runs the axiom gate over everything `main` leads to |
| **`VouchApp`** | Elm `Model`/`Msg`/`Cmd`/`Host`, visible-English `view`, `Project.lean` manifest, `Spec.lean` proofs | Per-app Swift, undeclared Apple frameworks, unauthenticated co-sign commands | `check-no-swift`, `check-frameworks`, `VouchApp/Spec.lean` + `#assert_all_axioms` |
| **`VouchOracle`** | Unpruned history replay (`evalFromHistory`) and independent cursor-based wire codec (`oracleHandleBytes`) | Any import outside `Init` and the oracle itself | `scripts/check-core` + `vouch-fuzz` |
| **`VouchJourneys`** | Hybrid English + Visible-English DSL stories, fault injection, `--spec` living documentation | In-memory policy mocks or synthetic `Ids.lean` hooks where visible labels belong | Real spawned `vouch-cosigner` process + `SPEC.md` CI diff + `journey-qa` |

Look closely at `scripts/check-core`. Humans and coding agents alike love convenience imports: when an oracle needs LEB128 varints or a window-expiry predicate, the path of least resistance is `import VouchCore.Policy` and reusing `live` or `encodeNat`. The instant an oracle shares a helper with the engine under test, differential fuzzing goes blind to any bug inside that shared helper. So `scripts/check-core` asks Lean rather than reading source text: it loads the compiled modules and walks the import graph Lean actually built. It fails if the transitive imports of `VouchCore` leave `Init` and the core itself, if any core declaration mentions `IO`, `BaseIO`, `EIO`, or anything else under `Init.System`, if anything the core declares or leads to carries a `sorry`, an extra axiom, `@[extern]`, `@[implemented_by]`, `unsafe`, or `partial`, or if the transitive imports of `VouchOracle` leave `Init` and `VouchOracle` itself. An earlier version of this script matched regular expressions against the source, and it passed a core file containing `public import Std.Internal.UV`, a second import on the same line, a `BaseIO` value, and an `@[implemented_by]` placed after a string literal that the script took for the start of a comment. Each of those is now a negative control under `negative/seam/`. Be exact about what the oracle half establishes: the oracle cannot refer to any declaration of the core. It does not establish that the oracle's logic was written independently, and no import check can.

---

## Starting Outside-In: The First Failing English Journey

In classic GOOS, Chapter 4 begins by writing an end-to-end failing test for the Auction Sniper joining an auction and losing before bidding. We begin Vouch the exact same way: writing down what Alice sees and does on her phone to create her vault and co-sign her very first spend.

Notice two choices we make before `VouchApp` even exists:

1. **No mocked co-signer.** Before launching the app, the journey harness spawns the compiled `vouch-cosigner` executable as a real child OS process bound to `127.0.0.1` on an ephemeral port (`--port 0 --port-file ...`), passes that port into the app environment, and tears the process down inside a `try ... finally` block so failed runs never leak background daemons.
2. **No `Ids.lean` test-hook clutter.** Every text field, button, and budget readout is addressed by the exact visible English label a human or iOS VoiceOver user sees on screen (`"Vault name"`, `"Max per spend"`, `"Window cap"`, `"Window blocks"`, `"Lifetime cap"`, `"Create vault"`, `"Recipient"`, `"Amount"`, `"Block height"`, `"Approve with Face ID"`, `"Window spend"`, `"Lifetime spend"`). We will examine how `LeanNative`'s UIKit renderer and English Journey DSL make that work under the hood in Chapter 7; right now, pay attention to how clearly the outer test drives our domain boundaries.

When we first write our walking-skeleton journey in `VouchJourneys/Main.lean`, Alice creates `"Alice Treasury"` with a `100`-sat per-spend cap, a `250`-sat cap per `10`-block rolling window, and a `500`-sat lifetime cap, then approves a `60`-sat spend to `"bc1q-bob"` at block `100` behind Face ID:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#walking_skeleton_journey -->
```lean
def walkingSkeleton : Journey :=
  journey "Walking skeleton: Alice creates a vault and co-signs her first spend"
    "Alice configures a 2-of-2 vault with rolling-window and lifetime limits, authenticates with Face ID, and receives a MAC-tagged co-signature from the live co-signer."
  where
    step "Alice creates a vault with per-spend, rolling-window, and lifetime caps" do
      launchWithFreshCosigner
      enter "Alice Treasury" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      see "Co-signer" is "Connected"
      see "Owner key" is "Stored in Keychain"
      see "Status" is "Vault Alice Treasury ready"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 500"
      checkpoint "01-vault-ready"
        "Alice Treasury shows Window spend 0 of 250, Lifetime spend 0 of 500, and Connected co-signer"

    step "Alice approves 60 sats to bc1q-bob at block 100 behind Face ID" do
      enter "bc1q-bob" into "Recipient"
      enter "60" into "Amount"
      enter "100" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Approved 60 sats to bc1q-bob"
      see "Window spend" is "60 of 250"
      see "Lifetime spend" is "60 of 500"
      see "Last block" is "100"
      see "Approved spends" is "1"
      seePrefix "Co-signer" "Co-signed (mac-"
      checkpoint "02-first-spend-approved"
        "Alice Treasury shows Approved 60 sats to bc1q-bob with Window spend 60 of 250 and Lifetime spend 60 of 500"
```

Before our seams exist, that journey fails on line one. Look at how cleanly it dictates the exact list of components we need to grow—and nothing extra:

- A pure wire protocol carrying a one-time `configure` and any number of `approve` requests to the co-signer and returning `state`, `approved` (with a `mac-...` authentication tag), or `refused` responses;
- A thin `vouch-cosigner` server process holding `CosignerState` and answering framed TCP packets;
- A pure-Lean `VouchApp` whose setup screen configures the vault and saves the owner handle in Keychain, whose spend screen gates network requests behind Face ID (`"auth"`), and whose budget readouts reflect the co-signer's authoritative ledger.

Let's grow each seam inward from that outer specification.

---

## The Pure `ByteArray → ByteArray` Wire Seam

A common reflex in modern backend work is reaching for HTTP, JSON, TLS middleware, and an OpenAPI code generator for every internal boundary, even when the entire protocol has four request shapes.

For a high-assurance co-signer, that reflex is backwards. In Part III, this exact co-signer will run inside an AWS Nitro Enclave on `silo-os` over a raw `virtio-vsock` ring buffer with no Linux kernel, no POSIX sockets, and no HTTP parser. Every line of parsing code sitting inside the enclave belongs to our trusted computing base. If we define Vouch's protocol today as a small, total, deterministic `ByteArray → ByteArray` function inside `VouchCore/Wire.lean`, then `VouchCosigner` in Part II and `silo-os` in Part III run the **exact same bytes through the exact same proved parser**.

First, we define the co-signer's state and message types in `VouchCore/Wire.lean`:

<!-- snippet: code/vouch/VouchCore/Wire.lean#wire_types -->
```lean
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
```

Notice `CosignerState.configured : Bool := false`. Before a vault is configured with explicit `Limits`, the co-signer refuses to sign anything (`.unconfigured`). And it can be configured exactly once: the first `configure` fixes the vault's name and `Limits` for the life of the co-signer process, and every later one is answered `.alreadyConfigured` and changes nothing. Notice also `authTag : Nat` on `WireResp.approved`: in our Part II walking skeleton, `signApproval` computes a deterministic keyed 64-bit MAC tag binding `vaultName`, `limits`, `req`, and the post-approval ledger totals so the app displays a real server-issued approval receipt (`mac-...`). In Chapter 14, that stub upgrades cleanly to constant-time Ed25519 proved equal to its mathematical specification.

Next, `encodeReq`, `decodeReq`, `encodeResp`, and `decodeResp` serialize messages using single-byte tags (`1..4` for requests, `17..23` for responses) and unsigned LEB128 varints for arbitrary-precision `Nat` fields and UTF-8 scalar lengths:

<!-- snippet: code/vouch/VouchCore/Wire.lean#wire_codec -->
```lean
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
```

Look at the trailing `[]` pattern match inside every branch of `decodeReqList` and `decodeRespList`. Trailing garbage bytes are never silently ignored; if a frame holds even one extra byte past the end of a valid message, decoding returns `none`. And because our LEB128 decoder bounds its recursion fuel by `bs.length`, `decodeReq` is guaranteed by Lean's termination checker to finish on *every* `ByteArray` without hanging or panicking.

Sitting directly on top of the codec is `handleBytes`, the entire functional surface of the co-signer:

<!-- snippet: code/vouch/VouchCore/Wire.lean#handle_bytes -->
```lean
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
```

Look closely at the `.configure` branch. An earlier version of this handler accepted `configure` at any time and answered it by installing the new limits over a fresh, empty ledger. Every theorem still compiled and every journey still passed—and any client that could reach the socket could spend up to the cap, send `configure`, and spend up to the cap again, forever. `approvals_safe` was true and beside the point: it quantifies over lists of spend `Request`s, while the socket accepts `WireReq`s, and one of those erased the ledger the theorem depended on. A theorem has to quantify over what a compromised client can actually send.

So `configure` works once. The first one fixes the limits; after that the co-signer answers `.alreadyConfigured`, and no command on the wire touches the ledger except an approved spend. This does not authenticate whoever sends that first `configure`: the co-signer trusts its first caller, and the walking skeleton does nothing to bind that caller to the vault's owner. What it does guarantee is that once a vault has limits, nothing arriving over the wire can loosen them.

To say that as a theorem, we first write down what leaves the co-signer over a whole conversation, at both layers of the seam—decoded commands and raw frames:

<!-- snippet: code/vouch/VouchCore/Wire.lean#wire_approvals -->
```lean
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
```

Before we put a single byte onto a TCP socket, we prove in `VouchCore/WireProofs.lean` that our wire codec never loses or mangles data and that bad inputs never corrupt state. By strong induction on `Nat` for LEB128 varints (`decodeNatAux_encodeNat`) and structural induction on characters and `Spend` lists, we prove lossless round-trips for *every* `WireReq` and `WireResp` alongside state immutability on refusals, unconfigured vaults, and malformed packets:

<!-- snippet: code/vouch/VouchCore/WireProofs.lean#wire_proofs -->
```lean
/-- Every `WireReq` decodes back to itself after encoding. -/
theorem decodeReq_encodeReq (req : WireReq) :
    decodeReq (encodeReq req) = some req := by
  simpa [decodeReq, encodeReq] using decodeReqList_encodeReqList req

/-- Every `WireResp` decodes back to itself after encoding. -/
theorem decodeResp_encodeResp (resp : WireResp) :
    decodeResp (encodeResp resp) = some resp := by
  simpa [decodeResp, encodeResp] using decodeRespList_encodeRespList resp

/-- A refused spend request over the wire leaves the co-signer state untouched. -/
theorem handleReq_refused_unchanged (st : CosignerState) (req : Request) (why : Refusal)
    (hcfg : st.configured = true) (hstep : step st.limits st.ledger req = .refused why) :
    handleReq st (.approve req) = (st, .refused why st.ledger) := by
  simp [handleReq, hcfg, hstep]

/-- An unconfigured vault refuses to co-sign and leaves state untouched. -/
theorem handleReq_unconfigured_unchanged (st : CosignerState) (req : Request)
    (hun : st.configured = false) :
    handleReq st (.approve req) = (st, .unconfigured) := by
  simp [handleReq, hun]

/-- Malformed request bytes never mutate `CosignerState`. -/
theorem handleBytes_malformed_unchanged (st : CosignerState) (raw : ByteArray)
    (hbad : decodeReq raw = none) :
    handleBytes st raw = (st, encodeResp (.badRequest "malformed wire request")) := by
  simp [handleBytes, hbad]
```

Then comes the theorem the co-signer exists for, stated over every sequence of commands a compromised phone could send and, one layer out, over every sequence of byte frames that could arrive on the socket:

<!-- snippet: code/vouch/VouchCore/WireProofs.lean#wire_safety -->
```lean
/-- No sequence of wire commands, `configure` included, can make a freshly started co-signer
approve spends that break `Safe` for the limits of the first `configure` it was sent: every
window stays within that `maxPerWindow` and the lifetime total within that `maxLifetime`.
Before any `configure`, it approves nothing at all. -/
theorem wire_approvals_safe (cmds : List WireReq) :
    match firstConfigured cmds with
    | some lim => Safe lim (wireApprovals {} cmds)
    | none => wireApprovals {} cmds = [] :=
  wireApprovals_safe_fresh cmds rfl rfl

/-- The same guarantee over raw bytes: whatever frames arrive on the socket, well-formed or
not, the spends whose replies say `approved` stay `Safe` for the first configured limits. -/
theorem bytes_approvals_safe (raws : List ByteArray) :
    match firstConfigured (raws.filterMap decodeReq) with
    | some lim => Safe lim (bytesApprovals {} raws)
    | none => bytesApprovals {} raws = [] := by
  rw [bytesApprovals_eq]
  exact wire_approvals_safe _
```

`Safe` is Chapter 1's specification, unchanged: every approved spend within the per-request cap, block heights never moving backward, every window within `maxPerWindow`, and the lifetime total within `maxLifetime`. What changed is the quantifier. `wire_approvals_safe` ranges over `List WireReq`—pings, status probes, spends, and as many `configure`s as the client cares to send—and `bytes_approvals_safe` ranges over `List ByteArray`, malformed frames included. Its negative control lives in `negative/mutants/configure-resets-ledger.patch`: `negative/check.sh` applies that patch, which restores the earlier ledger-resetting `configure`, to a copy of `Wire.lean` and fails CI unless these proofs then stop compiling.

Anyone who has debugged a hand-rolled binary protocol in C or Go knows how easy it is for an encoder and decoder to disagree on a multi-byte varint boundary (`127` vs `128`), an empty string, or field ordering inside a nested struct. Here, `decodeReq_encodeReq` and `decodeResp_encodeResp` erase that entire bug class across every value representable in Lean, before the server ever binds a port.

---

## The 50-Line Co-Signer Process

Because `VouchCore.Wire` owns framing (`framePacket` / `unframePacket`, a 4-byte big-endian length prefix capped at 1 MiB) and transition semantics (`handleBytes`), the standalone `vouch-cosigner` binary in `VouchCosigner/Main.lean` has almost nothing left to do. It binds `127.0.0.1` (writing its chosen port atomically to `--port-file` when `--port 0` is requested), holds a `Std.Mutex CosignerState`, and pumps framed byte slices straight through `handleBytes`:

<!-- snippet: code/vouch/VouchCosigner/Main.lean#cosigner_main -->
```lean
/-- Serve framed `VouchCore` requests on one TCP connection; every decision is `handleBytes`. -/
partial def serveClient (state : Std.Mutex CosignerState) (client : TCP.Socket.Client)
    (pending : ByteArray := .empty) : IO Unit := do
  match ← readFrame client pending with
  | none => pure ()
  | some (reqBytes, rest) =>
    let respBytes ← state.atomically do
      let st ← get
      let (st', out) := handleBytes st reqBytes
      set st'
      return out
    awaitPromise (client.native.send #[framePacket respBytes])
    serveClient state client rest
```

This is GOOS's "humble adapter" pattern carried all the way through. Look at `serveClient`: there isn't a single policy `if` statement, string parser, or magic constant anywhere in `VouchCosigner`. Every decision happens inside `handleBytes`, where theorems and differential fuzzing can reach it without spinning up a socket, while `vouch-journeys` still exercises the real `vouch-cosigner` executable over localhost TCP so framing, partial reads, and connection failures are tested against an honest OS boundary.

---

## Wiring the Pure-Lean App and Proving Its UI Invariants

On the client side of the socket sits `VouchApp`, built on `LeanNative`. Instead of splitting our iOS app across Swift view controllers, Objective-C bridges, and a core library—where every language boundary becomes an unverified seam—`VouchApp` writes its entire state machine, capability manifest, and declarative UIKit view tree in Lean 4.

First, `VouchApp/Project.lean` declares the exact host capabilities our generated Xcode project is permitted to link:

<!-- snippet: code/vouch/VouchApp/Project.lean#app_manifest -->
```lean
def manifest : Manifest where
  name := "Vouch"
  displayName := "Vouch"
  bundleId := "com.growingverified.vouch"
  uses := ["auth", "keychain.*"]
  usage := [
    ("NSFaceIDUsageDescription", "Approve vault spend requests with Face ID before contacting the co-signer.")
  ]
  uiTests := some { sources := [] }

def main := manifest.main
```

Because `uses` lists only `"auth"` (Face ID / `LocalAuthentication`) and `"keychain.*"`, `LeanNative`'s build checks (`check-no-swift` and `check-frameworks`) reject any stray Swift file or undeclared Apple framework automatically.

Inside `VouchApp/Core.lean`, we keep the entire Elm loop—`Model`, `Msg`, `Cmd`, `Host`, `update`, `cmds`, and `view`—100% pure so our theorems can inspect every transition without mocking I/O. Notice `ApprovalPhase` inside `Model`:

<!-- snippet: code/vouch/VouchApp/Core.lean#app_model -->
```lean
/-- In-flight phase of an interactive vault operation. -/
inductive ApprovalPhase where
  | idle
  | configuring (vaultName : String) (limits : Limits)
  | awaitingBiometric (req : VouchCore.Request)
  | awaitingCosigner (req : VouchCore.Request)
  deriving Repr, DecidableEq, Inhabited

/-- One entry in the vault's visible audit trail. -/
structure AuditEntry where
  approved : Bool
  summary : String
  detail : String
  deriving Repr, DecidableEq

/-- Pure UI state of the Vouch app. -/
structure Model where
  configured : Bool := false
  keychainSaved : Bool := false
  vaultName : String := ""
  limits : Limits := { maxPerRequest := 100, maxPerWindow := 250, windowBlocks := 10, maxLifetime := 500 }
  localLedger : Ledger := {}
  approvedSpends : List Spend := []
  vaultDraft : String := ""
  maxPerRequestDraft : String := ""
  maxPerWindowDraft : String := ""
  windowBlocksDraft : String := ""
  maxLifetimeDraft : String := ""
  recipientDraft : String := ""
  amountDraft : String := ""
  blockDraft : String := ""
  phase : ApprovalPhase := .idle
  biometricVerified : Bool := false
  cosignerStatus : String := "Not connected"
  status : String := "Set spending limits to create vault"
  lastAuthTag : Option String := none
  history : List AuditEntry := []
  deriving Repr, DecidableEq, Inhabited
```

And look at the three explicit command shapes in `Cmd` alongside the `Host` answers returned by Keychain, Face ID, and `vouch-cosigner`:

<!-- snippet: code/vouch/VouchApp/Core.lean#app_messages -->
```lean
/-- Asynchronous host answers from Keychain, Face ID, and the remote co-signer. -/
inductive Host where
  | keychainStored
  | vaultConfigured (vaultName : String) (limits : Limits)
  | biometricSucceeded
  | biometricFailed
  | cosignerApproved (ledger : Ledger) (authTag : Nat)
  | cosignerRefused (reason : Refusal)
  | cosignerOffline
  deriving Repr, DecidableEq

/-- All user and host messages handled by `VouchApp.update`. -/
inductive Msg where
  | setVaultName (s : String)
  | setMaxPerRequest (s : String)
  | setMaxPerWindow (s : String)
  | setWindowBlocks (s : String)
  | setMaxLifetime (s : String)
  | createVault
  | setRecipient (s : String)
  | setAmount (s : String)
  | setBlock (s : String)
  | requestBiometricApproval
  | host (h : Host)
  deriving Repr, DecidableEq

/-- Side-effect commands interpreted by `VouchApp.perform`. -/
inductive Cmd where
  | configureVault (vaultName : String) (limits : Limits)
  | authenticate (req : VouchCore.Request)
  | cosignApprove (req : VouchCore.Request)
  deriving Repr, DecidableEq
```

Notice how `ApprovalPhase` and `Cmd` turn biometric gating into a strict two-step state machine inside `update` and `cmds`:

- Tapping `"Approve with Face ID"` sends `Msg.requestBiometricApproval`. When `m.configured && m.phase == .idle`, `update` moves `phase` to `.awaitingBiometric req` with `biometricVerified := false`, and `cmds` emits `[Cmd.authenticate req]`—never `Cmd.cosignApprove`.
- Only when `Host.biometricSucceeded` arrives while `m.phase` is `.awaitingBiometric req` on a configured vault does `update` advance `phase` to `.awaitingCosigner req` with `biometricVerified := true`, and only on that exact transition does `cmds` emit `[Cmd.cosignApprove req]`.
- Even after `vouch-cosigner` replies with `Host.cosignerApproved remoteLedger authTag`, `VouchApp.update` re-evaluates `VouchCore.step m.limits m.localLedger req` locally and checks `remoteLedger == expectedLedger` before appending to `approvedSpends`—refusing to display a compromised or desynchronized server response!

<!-- snippet: code/vouch/VouchApp/Core.lean#app_update -->
```lean
def update : Msg → Model → Model
  | .setVaultName s, m => { m with vaultDraft := s }
  | .setMaxPerRequest s, m => { m with maxPerRequestDraft := s }
  | .setMaxPerWindow s, m => { m with maxPerWindowDraft := s }
  | .setWindowBlocks s, m => { m with windowBlocksDraft := s }
  | .setMaxLifetime s, m => { m with maxLifetimeDraft := s }
  | .createVault, m =>
    if m.phase == .idle then
      let name := draftVaultName m
      let lim := draftLimits m
      { m with
        phase := .configuring name lim
        biometricVerified := false
        status := "Connecting to co-signer…" }
    else m
  | .setRecipient s, m => { m with recipientDraft := s }
  | .setAmount s, m => { m with amountDraft := s }
  | .setBlock s, m => { m with blockDraft := s }
  | .requestBiometricApproval, m =>
    if m.configured && m.phase == .idle then
      let req := draftRequest m
      { m with
        phase := .awaitingBiometric req
        biometricVerified := false
        status := "Waiting for Face ID…" }
    else m
  | .host .keychainStored, m =>
    { m with keychainSaved := true }
  | .host (.vaultConfigured name lim), m =>
    match m.phase with
    | .configuring expectedName expectedLim =>
      if name == expectedName && lim == expectedLim then
        { m with
          configured := true
          vaultName := name
          limits := lim
          localLedger := {}
          approvedSpends := []
          history := []
          lastAuthTag := none
          phase := .idle
          biometricVerified := false
          cosignerStatus := "Connected"
          status := s!"Vault {name} ready" }
      else m
    | _ => m
  | .host .biometricSucceeded, m =>
    match m.phase with
    | .awaitingBiometric req =>
      if m.configured then
        { m with
          phase := .awaitingCosigner req
          biometricVerified := true
          status := "Co-signing request…" }
      else
        { m with phase := .idle, biometricVerified := false }
    | _ => m
  | .host .biometricFailed, m =>
    match m.phase with
    | .awaitingBiometric _ =>
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        status := "Face ID cancelled" }
    | _ => m
  | .host (.cosignerApproved remoteLedger authTag), m =>
    match m.phase with
    | .awaitingCosigner req =>
      if m.configured && m.biometricVerified then
        match VouchCore.step m.limits m.localLedger req with
        | .approved expectedLedger =>
          if remoteLedger == expectedLedger then
            let fullTag := formatAuthTag authTag
            let shortTag := String.ofList (fullTag.toList.take 12)
            let entry : AuditEntry :=
              { approved := true
              , summary := s!"Approved {req.amount} sats to {req.recipient}"
              , detail := s!"Block {req.block} · {shortTag}" }
            { m with
              localLedger := expectedLedger
              approvedSpends := m.approvedSpends ++ [⟨req.block, req.amount⟩]
              recipientDraft := ""
              amountDraft := ""
              blockDraft := ""
              lastAuthTag := some fullTag
              phase := .idle
              biometricVerified := false
              cosignerStatus := s!"Co-signed ({shortTag})"
              status := s!"Approved {req.amount} sats to {req.recipient}"
              history := entry :: m.history }
          else
            { m with
              phase := .idle
              biometricVerified := false
              cosignerStatus := "Ledger mismatch"
              status := "Security alert: co-signer ledger mismatch" }
        | .refused _ =>
          { m with
            phase := .idle
            biometricVerified := false
            cosignerStatus := "Policy mismatch"
            status := "Security alert: co-signer violated vault policy" }
      else
        { m with phase := .idle, biometricVerified := false }
    | _ => m
  | .host (.cosignerRefused reason), m =>
    match m.phase with
    | .awaitingCosigner req =>
      let label := VouchCore.Refusal.describe reason
      let entry : AuditEntry :=
        { approved := false
        , summary := label
        , detail := s!"Block {req.block} · {req.amount} sats to {req.recipient}" }
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        cosignerStatus := "Connected"
        status := label
        history := entry :: m.history }
    | _ => m
  | .host .cosignerOffline, m =>
    match m.phase with
    | .configuring _ _ | .awaitingCosigner _ =>
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        cosignerStatus := "Unreachable"
        status := "Co-signer unreachable" }
    | _ => m

/-- Commands requested from a pre-state `m`. Notice `.cosignApprove` is emitted exclusively when
`Host.biometricSucceeded` arrives while `req` is in `.awaitingBiometric`. -/
def cmds : Msg → Model → List Cmd
  | .createVault, m =>
    if m.phase == .idle then
      [.configureVault (draftVaultName m) (draftLimits m)]
    else []
  | .requestBiometricApproval, m =>
    if m.configured && m.phase == .idle then
      [.authenticate (draftRequest m)]
    else []
  | .host .biometricSucceeded, m =>
    match m.phase with
    | .awaitingBiometric req =>
      if m.configured then [.cosignApprove req] else []
    | _ => []
  | _, _ => []
```

The declarative UIKit screen in `VouchApp/Core.lean` renders straight from `Model` using plain visible-English labels—no `Ids.lean` catalog anywhere in the package:

<!-- snippet: code/vouch/VouchApp/Core.lean#app_view -->
```lean
def auditRow (e : AuditEntry) : Html Msg :=
  let rowTone : Tone := if e.approved then .positive else .negative
  .col
    [ (Html.text e.summary .subheadline).tone rowTone
    , .text e.detail .caption ]

def setupView (m : Model) : Html Msg :=
  let canCreate : Option Msg := if m.phase == .idle then some .createVault else none
  .screen "Vouch" none
    [ .list
      [ .section "Create Vault" "Split spending authority with a policy-enforced co-signer."
          [ .input .plain "Vault name" "e.g. Alice Treasury" m.vaultDraft Msg.setVaultName none
          , .input .number "Max per spend" "e.g. 100" m.maxPerRequestDraft Msg.setMaxPerRequest none
          , .input .number "Window cap" "e.g. 250" m.maxPerWindowDraft Msg.setMaxPerWindow none
          , .input .number "Window blocks" "e.g. 10" m.windowBlocksDraft Msg.setWindowBlocks none
          , .input .number "Lifetime cap" "e.g. 500" m.maxLifetimeDraft Msg.setMaxLifetime none
          , .button "Create vault" .primary canCreate ]
      , .section "Co-Signer Connection" "Every approval is checked and MAC-tagged by the co-signer."
          [ .labeled "Co-signer" m.cosignerStatus
          , .labeled "Status" m.status ] ] ]

def vaultView (m : Model) : Html Msg :=
  let winUsed := VouchCore.windowSpent m.limits m.localLedger m.localLedger.lastBlock
  let canApprove : Option Msg :=
    if m.configured && m.phase == .idle then some .requestBiometricApproval else none
  let historyNodes : List (Html Msg) :=
    if m.history.isEmpty then
      [.text "No spend decisions yet" .caption]
    else
      m.history.map auditRow
  .screen m.vaultName none
    [ .list
      [ .section "Vault Budget"
          s!"Per-spend cap: {m.limits.maxPerRequest} sats · Rolling window: {m.limits.windowBlocks} blocks"
          [ .labeled "Window spend" s!"{winUsed} of {m.limits.maxPerWindow}"
          , .labeled "Lifetime spend" s!"{m.localLedger.lifetimeSpent} of {m.limits.maxLifetime}"
          , .labeled "Last block" (toString m.localLedger.lastBlock)
          , .labeled "Approved spends" (toString m.approvedSpends.length) ]
      , .section "Request Spend" "Face ID is required on device before the co-signer is contacted."
          [ .input .plain "Recipient" "e.g. bc1q-bob" m.recipientDraft Msg.setRecipient none
          , .input .number "Amount" "e.g. 60" m.amountDraft Msg.setAmount none
          , .input .number "Block height" "e.g. 100" m.blockDraft Msg.setBlock none
          , .button "Approve with Face ID" .primary canApprove ]
      , .section "Co-Signer & Status" ""
          [ .labeled "Co-signer" m.cosignerStatus
          , .labeled "Status" m.status
          , .labeled "Owner key" (if m.keychainSaved then "Stored in Keychain" else "Pending Keychain") ]
      , .section "Audit Trail" "Newest decision first; refusals never move the ledger."
          historyNodes ] ]

def view (m : Model) : Html Msg :=
  if m.configured then vaultView m else setupView m
```

At the thin impure edge (`VouchApp/App.lean`), `perform` interprets our three `Cmd` constructors against `Client.Keychain`, `Client.Auth.authenticate`, and our verified `VouchCore.Wire` framing over TCP:

<!-- snippet: code/vouch/VouchApp/App.lean#app_perform -->
```lean
/-- Effect interpreter: runs Face ID (`auth`), Keychain (`keychain.*`), and `VouchCore.Wire` TCP calls. -/
def perform (c : Cmd) (fx : Effects Host) : IO Unit :=
  match c with
  | .configureVault name lim =>
    discard <| IO.asTask (prio := .dedicated) do
      match ← callCosigner (.configure name lim) with
      | some (.state true confirmedName confirmedLim _) =>
        let saved ← (Client.Keychain.setText vaultKeychainItem confirmedName).call fx
        if saved matches .ok () then
          fx.post .keychainStored
        fx.post (.vaultConfigured confirmedName confirmedLim)
      | _ =>
        fx.post .cosignerOffline
  | .authenticate req =>
    discard <| IO.asTask (prio := .dedicated) do
      let prompt := s!"Approve {req.amount} sats to {req.recipient}"
      match ← (Client.Auth.authenticate prompt).call fx with
      | .ok _ => fx.post .biometricSucceeded
      | .error _ => fx.post .biometricFailed
  | .cosignApprove req =>
    discard <| IO.asTask (prio := .dedicated) do
      match ← callCosigner (.approve req) with
      | some (.approved nextLedger authTag) =>
        fx.post (.cosignerApproved nextLedger authTag)
      | some (.refused reason _) =>
        fx.post (.cosignerRefused reason)
      | _ =>
        fx.post .cosignerOffline
```

Now for the middle loop. Our walking-skeleton journey tests one happy approval, and our fault journey will test one cancelled Face ID prompt. What guarantees that six chapters from now, an engineer or coding agent adding a "Retry Last Spend" shortcut cannot emit `Cmd.cosignApprove` straight from a button tap without going through Face ID, or forge a `.host` message from a UI control, or display an `approvedSpends` list that violates `VouchCore.Safe`?

We state and prove all three obligations in `VouchApp/Spec.lean`. First, `Inv` couples `ApprovalPhase` and `biometricVerified` (`authGate`) with `Tracks` and `Safe` over `m.approvedSpends`, while `Target` forbids any view control from dispatching a `.host` answer or firing action buttons out of phase:

<!-- snippet: code/vouch/VouchApp/Spec.lean#app_spec -->
```lean
/-- Invariant preserved across every reachable `VouchApp` model. -/
structure Inv (m : Model) : Prop where
  /-- Co-signing is only active while `biometricVerified = true` on a configured vault. -/
  authGate :
    match m.phase with
    | .awaitingCosigner _ => m.biometricVerified = true ∧ m.configured = true
    | .awaitingBiometric _ => m.biometricVerified = false ∧ m.configured = true
    | .configuring _ _ => m.biometricVerified = false
    | .idle => m.biometricVerified = false
  /-- The UI's local ledger always tracks the session's approved spend list. -/
  tracks : Tracks m.limits m.localLedger m.approvedSpends
  /-- Every spend recorded as approved in the UI satisfies all four `VouchCore.Safe` caps. -/
  safe : Safe m.limits m.approvedSpends

/-- What a UI event dispatched from `view m` is allowed to emit: never a `.host` answer, and
action buttons only when their state guards hold. -/
def Target (m : Model) : Msg → Prop
  | .host _ => False
  | .requestBiometricApproval => m.configured = true ∧ m.phase = .idle
  | .createVault => m.phase = .idle
  | _ => True
```

After proving `init_inv`, `update_inv`, and `view_sat` (instantiating both `LeanNative.Spec` and `LeanNative.CmdSpec`), we derive three whole-trace theorems over *any* sequence of user gestures and asynchronous host responses (`List (Input Host)`):

<!-- snippet: code/vouch/VouchApp/Spec.lean#app_trace_theorem -->
```lean
/-- Over any interleaving of user events and host answers, every reachable UI session satisfies `Inv`. -/
theorem reachable_inv (inputs : List (Input Host)) :
    Inv (cmdApp.reach inputs).model :=
  cmdSpec.reachable_inv inputs

/-- Every spend recorded as approved in any reachable UI session obeys all four Vouch caps. -/
theorem reachable_spends_safe (inputs : List (Input Host)) :
    let m := (cmdApp.reach inputs).model
    Safe m.limits m.approvedSpends :=
  (reachable_inv inputs).safe

/-- No user tap, typed input, or host failure can ever emit `Cmd.cosignApprove req`: a spend command
leaves the app *only* upon `Input.host .biometricSucceeded` for that exact pending request. -/
theorem cosigner_cmd_requires_biometric (inputs : List (Input Host)) (k : Nat)
    (st : Step Model Msg Cmd Host) (hst : (cmdApp.traceFrom inputs)[k]? = some st)
    (req : VouchCore.Request) (hcmd : Cmd.cosignApprove req ∈ st.cmds) :
    st.input = .host .biometricSucceeded ∧
    st.before.model.configured = true ∧
    st.before.model.phase = .awaitingBiometric req ∧
    (st.before.step cmdApp st.input).1.model.biometricVerified = true := by
  obtain ⟨_, _, _, hcmds⟩ := cmdSpec.trace_origin inputs k st hst
  rcases hcmds with hempty | ⟨msg, hceq, horigin⟩
  · simp [hempty] at hcmd
  · rw [hceq] at hcmd
    obtain ⟨rfl, hphase, hcfg⟩ := cmds_cosignApprove_iff.mp hcmd
    rcases horigin with ⟨_, _, _, htarget⟩ | ⟨h, hinp, hmsgEq⟩
    · simp [cmdSpec, Target] at htarget
    · cases hmsgEq
      refine ⟨hinp, hcfg, hphase, ?_⟩
      rw [hinp]
      simp [Session.step, Session.apply, cmdApp, update, hphase, hcfg]
```

Read `cosigner_cmd_requires_biometric` carefully. Using `LeanNative`'s `cmdSpec.trace_origin`, it proves across every reachable execution trace `inputs` and every step index `k` that if `Cmd.cosignApprove req` appears in `st.cmds`, then the triggering input *was* `Input.host .biometricSucceeded` on a configured vault whose prior state was `.awaitingBiometric req`. No sequence of taps, text edits, or host errors can ever bypass that gate.

Finally, `VouchApp/Gate.lean` runs `Vouch.Gate`'s strict binary-integrity check across `Vouch`, `VouchCore`, and `VouchApp`—verifying all 1,754 constants in those namespaces and reachable from them, `LeanNative`'s included, in one pass. The one `partial` definition it accepts, by name, is the app's socket read loop, which no theorem mentions:

<!-- snippet: code/vouch/VouchApp/Gate.lean#app_gate -->
```lean
#assert_axioms VouchApp.init_inv
#assert_axioms VouchApp.update_inv
#assert_axioms VouchApp.view_sat
#assert_axioms VouchApp.reachable_inv
#assert_axioms VouchApp.reachable_spends_safe
#assert_axioms VouchApp.cosigner_cmd_requires_biometric
#assert_all_axioms Vouch VouchCore VouchApp allowing_partial VouchApp.recvReplyFrame
```

---

## Differential Fuzzing on Day One

At this point in a formal-methods paper, the authors usually declare victory: the policy engine has a machine-checked `approvals_safe` theorem, the wire codec has `decodeReq_encodeReq` and `decodeResp_encodeResp`, and the UI has `Spec` and `CmdSpec` invariants. Why would we also write a second implementation (`VouchOracle`) and a differential fuzzer (`vouch-fuzz`) inside our day-one walking skeleton?

Because **a theorem only proves that your code matches your theorem statement**. Two real-world failure modes slip right past formal proofs when a single team (or a single coding agent) writes both the implementation and the specification:

1. **Shared-helper blindness.** Look back at Chapter 1: `Policy.lean` defined `live`, and `Proofs.lean` defined `covers` using `live`. Suppose `live` had an off-by-one comparison (`now ≤ s.block + lim.windowBlocks` instead of `now < s.block + lim.windowBlocks`), keeping spends alive one block longer than intended. Both `step` and `Safe` would agree on that off-by-one, and `approvals_safe` would compile without a complaint!
2. **Encoding shape and parser rejections.** `decodeReq_encodeReq` proves that `VouchCore` can decode what `VouchCore` encoded. It does *not* check whether `VouchCore`'s wire bytes match an independent reading of the wire specification—for instance, whether `recent` spends on the wire are ordered newest-first or oldest-first, or whether both parsers reject the exact same truncated varints and invalid Unicode scalar values (`0xD800..0xDFFF` surrogates or `> 0x10FFFF`) on arbitrary mutated byte arrays.

When code generation is cheap, writing a second, radically simpler implementation from scratch takes minutes instead of weeks—provided the two share no code. `scripts/check-core` enforces only that `VouchOracle` imports nothing outside `Init` and itself; today's oracle still copies parts of the core's logic (its window test mirrors `live`), so it would repeat the off-by-one above.

Look at `VouchOracle/Oracle.lean`. Instead of maintaining a pruned `recent` list or cached `lastBlock` and `lifetimeSpent` counters like `VouchCore.Ledger`, `VouchOracle` stores the complete unpruned chronological history of approved `(height, amount)` pairs and recomputes every cap from scratch on every request:

<!-- snippet: code/vouch/VouchOracle/Oracle.lean#oracle_eval -->
```lean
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
```

Below `evalFromHistory`, `VouchOracle` also implements its own cursor-based `Array UInt8` wire serializer and parser (`putVarNat`, `takeVarNat`, `oracleHandleBytes`), completely independent of `VouchCore/Wire.lean`'s recursive `List UInt8` parser.

Then `Vouch/Fuzz.lean` (`vouch-fuzz`) locks the two worlds together using a deterministic SplitMix64 generator (`Rng`). On every run, it generates 1,000 random vault policies and multi-window request bursts—deliberately biasing toward zero amounts, exact `maxPerRequest` boundaries, backward block jumps, and `windowBlocks == 0`—followed by 4,000 random and bit-flipped malformed wire packets, checking both policy transitions and raw response bytes step by step. About one step in six, the generated client also sends a fresh `configure` with different caps in the middle of the stream; both sides must refuse it with identical bytes, and the co-signer behind the wire must still hold the first limits and the ledger the policy-level run has reached:

<!-- snippet: code/vouch/Vouch/Fuzz.lean#diff_fuzz -->
```lean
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
```

`Rng` is seeded deterministically, and CI runs the fuzzer twice: once with the built-in seed, as a fixed regression run, and once with `--seed` set to the first 16 hex digits of the commit SHA, so each commit explores different streams. Every run prints its seed, and any discrepancy between `VouchCore` and `VouchOracle` prints the seed, the command that replays it, the stream index, and the step index, so you can reproduce it in under a second. A seed that cannot be parsed is an error rather than a silent fallback to the default, and `scripts/check-fuzz-seed` checks on the built binary that different seeds give different runs. In Chapter 9 we will push this pattern further with coverage-guided mutation and delta-debugging shrinkers; having `VouchOracle` and `vouch-fuzz` alive in the walking skeleton means every wire or policy edit between now and Chapter 9 is already cross-checked against an independent brain.

---

## Closing the Day-One Loop

Let's step back and run the full walking-skeleton verification sequence inside `code/vouch/`:

```sh
cd code/vouch
lake build
./negative/check.sh
./scripts/check-core
./.lake/build/bin/vouch-test
./scripts/check-fuzz-seed
./.lake/build/bin/vouch-fuzz
./.lake/build/bin/vouch-fuzz --seed "0x$(git rev-parse HEAD | cut -c1-16)"
LEANNATIVE_DRIVER=wire ./.lake/build/bin/vouch-journeys --spec /tmp/vouch-wire --spec-out SPEC.md
```

In a handful of seconds on a laptop—before booting an iOS Simulator, and before writing a single feature beyond our minimal co-signing slice—look at what that sequence proves and checks:

- `lake build` compiles `VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, and `VouchJourneys`, kernel-checking `approvals_safe`, `wire_approvals_safe`, `bytes_approvals_safe`, `decodeReq_encodeReq`, `decodeResp_encodeResp`, and `VouchApp/Spec.lean`'s UI session and Face ID command-origin theorems, then running `#assert_all_axioms` across the verified namespaces.
- `./negative/check.sh` compiles nineteen intentional cheats (`sorry`, an extra axiom, and `implemented_by`, `extern`, `unsafe`, `partial`, `opaque`, `csimp`, `@[init]` and `_unsafe_rec` swaps, inside the gated namespace and one call away from it, including ones aimed at an executable's `main` and at the `allowing_partial` list) and confirms the axiom gate rejects every one of them for the planted reason; hands `check-core` fourteen modules it must refuse; then plants a ledger-resetting `configure` in a copy of the wire handler and confirms the wire safety proofs reject it.
- `./scripts/check-core` verifies, from the import graph Lean built, that `VouchCore` imports nothing outside `Init` and itself and mentions no `IO` (ready for `silo-os` in Part III), and that `VouchOracle` imports nothing outside `Init` and itself.
- `vouch-fuzz` fires tens of thousands of multi-window spend steps and mutated wire byte arrays against `VouchCore` and `VouchOracle` with zero discrepancies, once from the fixed seed and once from a seed taken from the commit.
- `vouch-journeys --spec` spawns the real `vouch-cosigner` TCP server, drives `VouchApp` through its walking-skeleton and fault journeys by its visible English UI labels, shuts `vouch-cosigner` down cleanly, records message/command/capability coverage in `coverage.json`, and writes `code/vouch/SPEC.md` straight from the passing run.

Compare that day-one baseline to a conventional prototype full of mocked HTTP clients and unchecked glue. We didn't slow down by months of upfront "formal modeling" in a separate specification tool, and we didn't paint ourselves into an untestable corner. Starting outside-in from an English Journey gave us honest process boundaries; keeping `VouchCore` pure gave us fast proofs and an enclave-ready `ByteArray → ByteArray` core; and adding negative controls on day one ensured none of our gates can quietly go to sleep as Vouch grows across Chapters 5 through 9.
