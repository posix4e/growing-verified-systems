# Growing Verified Systems, Guided by Proofs

*Journeys, Invariants, Unikernels, and Truthful CI in the Age of AI*

**Read online:** [Live Web-Book](https://posix4e.github.io/growing-verified-systems/) · [Manuscript & Tooling Roadmap](ROADMAP.md) · [Interactive Binary-Secrecy + `leancov` Inspector Preview](https://posix4e.github.io/lean-unique/inspector.html) · [Lean Uniqueness & FRO 2027 Roadmap](https://posix4e.github.io/lean-unique/roadmap.html)

In 2009, [*Growing Object-Oriented Software, Guided by Tests*](http://www.growing-object-oriented-software.com/) (GOOS) taught a generation of engineers how to grow reliable systems from the outside in using walking skeletons, real acceptance tests, and fast inner unit loops.

That book assumed typing code was expensive. Today, generating code is almost free—while **specifying what must never break, catching plausible lies, and minimizing what you have to trust** have become the whole job. Practices that once looked like NASA cosplay—machine-checked formal proofs, multimodal visual QA on every commit, independent reference implementations, continuous differential fuzzing, and bare-metal unikernels without Linux—are now practical for a single engineer or a small team.

This repository holds both the manuscript and the compiling, proof-gated companion codebase (**Vouch**, a 2-of-2 policy-enforced co-signing vault written in [Lean 4](https://lean-lang.org/)). Across five parts, Vouch is grown from the outside in and hardened down to bare metal:

- **Visible-English [`LeanNative`](https://github.com/LeanNative/leannative) Journeys & `journey-qa`:** Grown outside-in from hybrid inline English + Visible-English DSL journeys (`VouchJourneys`, zero `Ids.lean` identifier clutter and zero per-app Swift) driving `VouchApp` over localhost TCP against a real spawned `vouch-cosigner` process—producing sub-second headless `--wire` checks, `code/vouch/SPEC.md` living specifications (`--spec`), booted iOS Simulator glass evidence (`ui-tests` + `journey-media` PNGs and stitched H.264 MP4 video), and `journey-qa` audits. With its default backend, which is what CI runs, `journey-qa` compares the English checkpoints with the DSL trace text by string and keyword rules; it does not look at screenshots or video and passes checkpoints rewritten to be false. The three-way audit including images needs an external model backend to be configured.
- **`Spec` / `CmdSpec` UI Invariants & Rolling-Window `Safe` Proofs:** Kernel-checked theorems—proving `approvals_safe` (`Safe` across arbitrary spend request sequences), lossless LEB128 wire round-trips (`decodeReq_encodeReq`, `decodeResp_encodeResp`) and refusal/malformed state immutability, and `LeanNative.Spec` / `CmdSpec` session and command-origin theorems (`view_sat`; `reachable_spends_safe`, which is about the app's own record of approved spends; and `cosigner_cmd_requires_biometric`, which states that a spend command is emitted only on the `biometricSucceeded` host message for that pending request, not that Face ID ran)—gated by `#assert_axioms` and `#assert_all_axioms` (`Vouch/Gate.lean`, `VouchApp/Gate.lean`) rejecting `sorryAx`, extra axioms, `implemented_by`, `extern`, and `unsafe`, exercised by deliberate cheat negative controls (`negative/check.sh`). The gate and `check-core` can be evaded; see [Known Gaps](ROADMAP.md#known-gaps-in-the-companion-code).
- **`VouchOracle` Differential Fuzzing:** A second policy and cursor-based wire implementation (`VouchOracle`, checked by `scripts/check-core` to import nothing from `VouchCore`, though it copies parts of the core's logic) replaying full unpruned history against deterministic SplitMix64 multi-window spend bursts and mutated wire packets (`vouch-fuzz`, which CI runs once from a fixed seed and once seeded from the commit). Planned: [`leancov`](https://github.com/LeanNative/leancov) source-level branch coverage and Cognitive CRAP.
- **Shrinking the Server onto [`silo-os`](https://github.com/posix4e/silo-os) with Remote Attestation:** Because `VouchCore` is isolated behind a pure `ByteArray → ByteArray` boundary (`handleBytes`) with zero UI or `IO` imports, Part III deletes Linux, libc, and POSIX sockets underneath the co-signer, lifting `handleBytes` untouched onto a bare-metal `silo-os` enclave unikernel tested against lying virtio/vsock devices and verified from `VouchApp` via cryptographic Nitro/TDX remote attestation.
- **Two-Level Side-Channel & Binary-Assurance Architecture (`@[secret]`/`@*` + Standalone `lean-bincheck`):** Planned. Part IV will upgrade the unkeyed display-hash stub to constant-time Ed25519 proved equal to a separately written specification (`Ct = Spec`) and compare four assurance approaches before landing on a Tool-vs-Oracle split: applications run Lean's `@[secret]`/`@*` unique-ownership contracts plus standalone **`lean-bincheck`** (consuming `.secret.json` across both x86-64 ELF and ARM64 Mach-O — Tier 1 fast PR gate enforcing Intel DOIT / ARMv8.4 DIT opcode allowlists, branch/address taint, `%rsp`/`sp` stack-spill checks, and Clang `-O3` DSE-resistant wipes; Tier 2 opt-in/release kernel equivalence proofs) with no per-app Valgrind or `dudect`, while `Valgrind` (mutation corpus), per-CPU-stepping `dudect`, and runtime stack/heap sentinel canary probes move one level up as independent oracles testing `lean-bincheck` itself (documenting hardware-only residuals: `DOITM`/`PSTATE.DIT` drop, GoFetch/DMP, and Hertzbleed). Today `lean-bincheck` is an early, unproved linter over `objdump -d` text, not a lift into Lean; this design is partly implemented there and nothing in this repository runs it.

## Drafted Manuscript & Blueprint

Every code listing in the manuscript carries a `<!-- snippet: path#region -->` anchor verified byte-for-byte against compiling files in `code/vouch/` (`26` regions checked on every build):

| File | Chapter / Blueprint | Focus & Verified Artifacts |
|---|---|---|
| [`OUTLINE.md`](OUTLINE.md) | *Full Book Blueprint (19 Chapters + 2 Appendices)* | Five-part roadmap from outside-in `LeanNative` apps to `silo-os` unikernels, planned `@[secret]`/`@*` + standalone `lean-bincheck` (DOIT/DIT allowlists & 3-oracle tool self-verification), and truthful CI |
| [`ROADMAP.md`](ROADMAP.md) | *Manuscript Status & Companion Tooling Roadmap* | Status table for all 19 chapters + 2 appendices (including PR #2 Ch. 15 reconciliation) plus horizons for `LeanNative` PR #112, `lean-unique` FRO 2027 alignment, interactive DOIT/DIT workbench preview, standalone `lean-bincheck`, and `winnow-lean#157`; lists what CI runs today, what is planned, and known gaps in the companion code |
| [`chapters/01-when-code-became-free.md`](chapters/01-when-code-became-free.md) | *Chapter 1: When Code Became Free* | Why cheap code inverts GOOS's economics, the Three Loops, Vouch's sliding-window `Policy.lean`, `approvals_safe` over observable outputs, and `#assert_all_axioms` + `negative/check.sh` |
| [`chapters/04-the-walking-skeleton.md`](chapters/04-the-walking-skeleton.md) | *Chapter 4: The Walking Skeleton* | Day-one vertical slice across all five TCB seams: LEB128 wire codec + round-trip proofs, 50-line `vouch-cosigner` TCP process, zero-Swift `VouchApp` + `Spec` / `CmdSpec` Face ID theorems, and `VouchOracle` + `vouch-fuzz` |
| [`chapters/07-typed-journeys-and-journey-qa.md`](chapters/07-typed-journeys-and-journey-qa.md) | *Chapter 7: English Journeys and Journey QA* | VoiceOver visible-English selectors, hybrid inline English + Visible-English Lean 4 `do`-DSL, fail-closed fault injection (`failNext "auth"`, killing `vouch-cosigner`), `--spec` `SPEC.md` generation, real iOS Simulator glass screenshots, and `journey-qa` (default backend: string and keyword comparison of English checkpoints with the DSL trace text; images are judged only with an external model backend) |

## Vouch's Five TCB Seams (`code/vouch/`)

All companion code lives inside one Lean 4 Lake workspace (`code/vouch/`) partitioned into five strict seams:

| Seam & Path | Responsibility | Boundary Rule | Enforcing Gate |
|---|---|---|---|
| **`VouchCore`** (`VouchCore/`, `Vouch/`) | Pure rolling-window spending policy (`step`, `approvals`), LEB128 wire codec (`handleBytes`), `approvals_safe`, and `WireProofs.lean` | Transitive imports stay inside `Init` and the core; no `IO`; zero `sorry`, extra axioms, `implemented_by`, `extern`, `unsafe`, or `partial`, in the core or in anything it leads to | `scripts/check-core`, `Vouch/Gate.lean`, `negative/check.sh` |
| **`VouchCosigner`** (`VouchCosigner/`) | ~50-line localhost TCP server (`vouch-cosigner`) framing byte slices into `VouchCore.Wire.handleBytes`, ready to lift onto `silo-os` vsock | Contains zero policy branches or parsing logic outside `handleBytes` | `vouch-journeys` (ephemeral process lifecycle), `VouchCosigner/Gate.lean` (axiom gate over everything `main` leads to) |
| **`VouchApp`** (`VouchApp/`) | Pure-Lean `LeanNative` iOS/Mac app (`Model`, `Msg`, `update`, `cmds`, `view`) with visible-English labels, `auth` + `keychain.*` manifest (`0` Swift), and `VouchApp/Spec.lean` UI invariants | Links only declared Apple frameworks; `Cmd.cosignApprove` unreachable without `Host.biometricSucceeded` | `VouchApp/Gate.lean` (`#assert_all_axioms`), `check-no-swift`, `check-frameworks` |
| **`VouchOracle`** (`VouchOracle/`, `Vouch/Fuzz.lean`) | Second, unpruned-history policy evaluator (`evalFromHistory`) and cursor-based wire codec (`oracleHandleBytes`) hammered against `VouchCore` | Imports nothing outside `Init` and itself, so it refers to no declaration of `Vouch` or `VouchCore` (an import check; it copies parts of their logic) | `scripts/check-core`, `vouch-fuzz` (`1,000` streams + malformed-byte checks, once from a fixed seed and once seeded from the commit) |
| **`VouchJourneys`** (`VouchJourneys/`, `SPEC.md`) | Four end-to-end hybrid English journeys (`vouch-journeys`) spawning and terminating real `vouch-cosigner` processes across `--wire` and iOS Simulator | Drives visible English labels only (`0` element IDs) and leaves zero stray `vouch-cosigner` processes | `vouch-journeys --spec` (`SPEC.md` diff), `ui-tests`, `journey-media`, `journey-qa` |

## Repository Layout

- `chapters/` — Drafted manuscript chapters in Markdown with byte-for-byte snippet anchors into `code/vouch/`.
- `OUTLINE.md` — Complete 19-chapter and 2-appendix book blueprint.
- `ROADMAP.md` — Canonical manuscript status table and companion tooling horizons (`LeanNative` PR #112, `lean-unique` roadmap & inspector, `winnow-lean#157`).
- `media/` — Real Vouch iOS Simulator checkpoint PNGs embedded in Chapter 7 and copied into `dist/media/`.
- `book.json` — Book metadata and chapter navigation manifest consumed by `scripts/build.mjs`.
- `code/vouch/` — Unified Lean 4 companion workspace (`VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, `VouchJourneys`), `SPEC.md` living specification, `scripts/check-core`, and `negative/check.sh`.
- `scripts/` — Zero-dependency static web-book builder (`build.mjs`), byte-for-byte snippet drift verifier (`--check` / `--sync`), mutation negative-control test (`test-build.mjs`), and print-ready stylesheet (`style.css`).
- `.github/workflows/ci.yml` & `.github/workflows/pages.yml` — CI pipeline (runs today: checking Lean proofs, `sorry` freedom, negative controls, TCB seam isolation, unit tests, fixed-seed differential fuzzing, headless wire journeys, `SPEC.md` freshness, `journey-qa` with its default heuristic backend on the wire bundle, and snippet drift; planned and not run: `lean-bincheck`, `leancov`, Cognitive CRAP, AST mutation, coverage-guided fuzzing, and Simulator jobs) plus GitHub Pages deployment, after CI succeeds on `main`, to `https://posix4e.github.io/growing-verified-systems/`.

## Verify and Build

### 1. Headless Proofs, Negative Controls, TCB Seams, Fuzzer, Living Spec, and Wire Journey QA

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
./.lake/packages/leannative/framework/native/ci/journey-qa /tmp/vouch-wire
cd ../..
```

### 2. Real iOS Simulator Glass, Video Stitching, and Journey QA

Requires macOS with Xcode and an iOS Simulator runtime (uses the pinned `LeanNative` package fetched into `code/vouch/.lake/packages/leannative` by `lake build`):

```sh
APP_DIR=code/vouch APP_ROOT=VouchApp SCHEME=Vouch \
  code/vouch/.lake/packages/leannative/framework/native/ci/build-ios Debug iossim
APP_DIR=code/vouch APP_ROOT=VouchApp SCHEME=Vouch \
  UI_PREPARED=1 UI_OUT=/tmp/vouch-sim-ui \
  UI_JOURNEY="`pwd`/code/vouch/.lake/build/bin/vouch-journeys" \
  code/vouch/.lake/packages/leannative/framework/native/ci/ui-tests
code/vouch/.lake/packages/leannative/framework/native/ci/journey-media /tmp/vouch-sim-ui /tmp/vouch-sim-media
code/vouch/.lake/packages/leannative/framework/native/ci/journey-qa /tmp/vouch-sim-ui \
  --media /tmp/vouch-sim-media --require-png --require-video
```

### 3. Snippet-Verifier Negative Control, Byte-for-Byte Snippet Check, and Web-Book Build

```sh
node scripts/test-build.mjs
node scripts/build.mjs --check
node scripts/build.mjs
```

Open `dist/index.html` in a browser (or print any chapter to PDF via your browser's print dialog).
