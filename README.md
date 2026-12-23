# Growing Verified Systems, Guided by Proofs

*Journeys, Invariants, Unikernels, and Truthful CI in the Age of AI*

**Read online:** [Live Web-Book](https://posix4e.github.io/growing-verified-systems/) · [Manuscript & Tooling Roadmap](ROADMAP.md) · [Interactive Binary-Secrecy + `leancov` Inspector Preview](https://leanplusplus.github.io/lean-unique/inspector.html) · [Lean Uniqueness & FRO 2027 Roadmap](https://leanplusplus.github.io/lean-unique/roadmap.html)

In 2009, [*Growing Object-Oriented Software, Guided by Tests*](http://www.growing-object-oriented-software.com/) (GOOS) taught a generation of engineers how to grow reliable systems from the outside in using walking skeletons, real acceptance tests, and fast inner unit loops.

That book assumed typing code was expensive. Today, generating code is almost free—while **specifying what must never break, catching plausible lies, and minimizing what you have to trust** have become the whole job. Practices that once looked like NASA cosplay—machine-checked formal proofs, multimodal visual QA on every commit, independent reference implementations, continuous differential fuzzing, and bare-metal unikernels without Linux—are now practical for a single engineer or a small team.

This repository holds both the manuscript and the compiling, proof-gated companion codebase (**Vouch**, a policy-enforced co-signing vault written in [Lean 4](https://lean-lang.org/); Stage 1 uses a localhost co-signer with a shared-key RFC 2104 HMAC-SHA256 approval tag verified by the app, upgrading to asymmetric 2-of-2 constant-time Ed25519 keys in Part IV). Across five parts, Vouch is grown from the outside in and hardened down to bare metal:

- **Visible-English [`LeanNative`](https://github.com/LeanNative/leannative) Journeys & `journey-qa`:** Grown outside-in from hybrid inline English + Visible-English DSL journeys (`VouchJourneys`, zero `Ids.lean` identifier clutter and zero per-app Swift) driving `VouchApp` over localhost TCP against one real `vouch-cosigner` process—one long journey that runs on a booted iOS Simulator only (`ui-tests`: PNG checkpoints and a screen recording; there is no headless mode), a `code/vouch/SPEC.md` living specification that must equal the one the passing Simulator run writes, strict `journey-qa` audits. With its default heuristic backend, which is what CI runs, `journey-qa` requires each quoted string, number and approval/refusal word in a checkpoint's claim to be in the text macOS Vision OCR reads in that checkpoint's PNG, and fails the run on a claim it cannot check. It judges no image beyond OCR text; that needs an external model backend to be configured. Source coverage and CRAP are strictly local human/agent tools in [`leanplusplus/lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck), deliberately kept out of CI.
- **`Spec` / `CmdSpec` UI Invariants & Rolling-Window `Safe` Proofs:** Kernel-checked theorems—proving `approvals_safe` (`Safe` across arbitrary spend request sequences), one-shot `configure` safety across arbitrary wire and byte streams (`wire_approvals_safe`, `bytes_approvals_safe`), lossless canonical LEB128 wire round-trips (`decodeReq_encodeReq`, `decodeResp_encodeResp`) and refusal/malformed state immutability, and `LeanNative.Spec` / `CmdSpec` session, command-origin, and coupled UI+co-signer theorems (`view_sat`; `reachable_spends_safe` over the UI's own verified `approvedSpends`; `coupled_spends_safe` over interleaved UI inputs, dropped replies, and co-signer wire frames; and `cosigner_cmd_requires_biometric`, which proves `Cmd.cosignApprove req` is emitted only on `Host.biometricSucceeded` while waiting in `awaitingBiometric req`—leaving the impure `VouchApp.perform` host boundary and Debug-only `VOUCH_SIM_E2E_AUTH` override explicitly outside the proof)—gated by `#assert_axioms`, `#assert_all_axioms`, and `#assert_exe_axioms` (`Vouch/Gate.lean`, `VouchApp/Gate.lean`, `VouchCosigner/Gate.lean`) walking the full transitive dependency closure outside the Lean toolchain to reject `sorryAx`, extra axioms, `implemented_by`, `extern`, `unsafe`, `opaque`/`partial`, `csimp`, `@[init]`, and `_unsafe_rec` swaps, exercised by 34 deliberate negative controls (`negative/check.sh`).
- **`VouchOracle` Differential Fuzzing & HMAC-SHA256 Verification:** An independent clean-room policy, canonical LEB128 wire, and pure-functional HMAC-SHA256 oracle (`VouchOracle`, checked by `scripts/check-core` via Lean's real compiled import graph to import nothing outside `Init` and itself) replaying full unpruned history with no copied `wireRecent` cache against `VouchCore`'s policy engine, wire codec, and RFC 2104 HMAC-SHA256 tagger (both verified against RFC 4231 test vectors and non-truncation `5` vs `5 + 2^64` tests in `vouch-test`). `vouch-fuzz` runs both a fixed regression seed and a commit-SHA-seeded run in CI across widened inputs (unordered caps, values near/above `2^64`, non-ASCII Unicode, UTF-16 surrogates, out-of-range scalars, and non-canonical LEB128). [LeanCov](https://github.com/leanplusplus/leancov) (now bundled as a local human/CLI tool in [`lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck), deliberately kept out of CI) measures source-level branch coverage and reports McCabe and Cognitive CRAP per function. Planned: coverage-guided fuzzing.
- **Shrinking the Server onto [`silo-os`](https://github.com/posix4e/silo-os) with Remote Attestation:** Because `VouchCore` is isolated behind a pure `ByteArray → ByteArray` boundary (`handleBytes`) with zero UI or `IO` imports, Part III deletes Linux, libc, and POSIX sockets underneath the co-signer, lifting `handleBytes` untouched onto a bare-metal `silo-os` enclave unikernel tested against lying virtio/vsock devices and verified from `VouchApp` via cryptographic Nitro/TDX remote attestation.
- **Two-Level Side-Channel & Binary-Assurance Architecture (`@[secret]`/`@*` + Local `lean-bincheck`):** Planned for Stage 2 / Part IV (strictly a local developer tool / compiler research pass, **not** an automated CI job in this repository). Part IV will upgrade the Stage 1 shared-key HMAC-SHA256 approval tag to constant-time Ed25519 proved equal to a separately written specification (`Ct = Spec`) and compare four assurance approaches before landing on a Tool-vs-Oracle split: applications use Lean's `@[secret]`/`@*` unique-ownership contracts plus **`lean-bincheck`** (in-tree in [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4) as an early unproved linter/pass, not run in this repository's CI) with no per-app Valgrind or `dudect`, while `Valgrind` (mutation corpus), per-CPU-stepping `dudect`, and runtime stack/heap sentinel canary probes move one level up as independent oracles testing `lean-bincheck` itself (documenting hardware-only residuals: `DOITM`/`PSTATE.DIT` drop, GoFetch/DMP, and Hertzbleed).

## Drafted Manuscript & Blueprint

Every code listing in the manuscript carries a `<!-- snippet: path#region -->` anchor verified byte-for-byte against compiling files in `code/vouch/` (`27` regions checked on every build):

| File | Chapter / Blueprint | Focus & Verified Artifacts |
|---|---|---|
| [`OUTLINE.md`](OUTLINE.md) | *Full Book Blueprint (19 Chapters + 2 Appendices)* | Five-part roadmap from outside-in `LeanNative` apps to `silo-os` unikernels, planned `@[secret]`/`@*` + standalone `lean-bincheck` (DOIT/DIT allowlists & 3-oracle tool self-verification), and truthful CI |
| [`ROADMAP.md`](ROADMAP.md) | *Manuscript Status & Companion Tooling Roadmap* | Status table for all 19 chapters + 2 appendices (including PR #2 Ch. 15 reconciliation) plus horizons for `LeanNative` PR #112, `lean-unique` FRO 2027 alignment, interactive DOIT/DIT workbench preview, standalone `lean-bincheck`, and `winnow-lean#157`; lists what CI runs today, what is planned, and known gaps in the companion code |
| [`chapters/01-when-code-became-free.md`](chapters/01-when-code-became-free.md) | *Chapter 1: When Code Became Free* | Why cheap code inverts GOOS's economics, the Three Loops, Vouch's sliding-window `Policy.lean`, `approvals_safe` over observable outputs, and `#assert_all_axioms` + `negative/check.sh` |
| [`chapters/04-the-walking-skeleton.md`](chapters/04-the-walking-skeleton.md) | *Chapter 4: The Walking Skeleton* | Day-one vertical slice across all five TCB seams: canonical LEB128 wire codec + one-shot `configure` safety proofs + HMAC-SHA256 tags, ~90-line `vouch-cosigner` TCP process, zero-Swift `VouchApp` + `Spec` / `CmdSpec` invariants, and independent `VouchOracle` + commit-seeded `vouch-fuzz` |
| [`chapters/07-typed-journeys-and-journey-qa.md`](chapters/07-typed-journeys-and-journey-qa.md) | *Chapter 7: English Journeys and Journey QA* | VoiceOver visible-English selectors, hybrid inline English + Visible-English Lean 4 `do`-DSL, why few long journeys, run on the Simulator only, failing closed when `vouch-cosigner` is killed, the `SPEC.md` a passing run writes, real iOS Simulator glass screenshots, strict `journey-qa` (default backend: each claim's quoted text and numbers checked against the OCR text of its own screenshot; images are judged beyond OCR only with an external model backend), and what LeanCov measures of the suites and the journey |

## Vouch's Five TCB Seams (`code/vouch/`)

All companion code lives inside one Lean 4 Lake workspace (`code/vouch/`) partitioned into five strict seams:

| Seam & Path | Responsibility | Boundary Rule | Enforcing Gate |
|---|---|---|---|
| **`VouchCore`** (`VouchCore/`, `Vouch/`) | Pure rolling-window spending policy (`step`, `approvals`), LEB128 wire codec (`handleBytes`), `approvals_safe`, and `WireProofs.lean` | Transitive imports stay inside `Init` and the core; no `IO`; zero `sorry`, extra axioms, `implemented_by`, `extern`, `unsafe`, or `partial`, in the core or in anything it leads to | `scripts/check-core`, `Vouch/Gate.lean`, `negative/check.sh` |
| **`VouchCosigner`** (`VouchCosigner/`) | ~90-line localhost TCP server (`vouch-cosigner`) framing byte slices into `VouchCore.Wire.handleBytes`, ready to lift onto `silo-os` vsock | Contains zero policy branches or parsing logic outside `handleBytes` | `vouch-journeys` (one real process shared by the run), `VouchCosigner/Gate.lean` (axiom gate over everything `main` leads to) |
| **`VouchApp`** (`VouchApp/`) | Pure-Lean `LeanNative` iOS/Mac app (`Model`, `Msg`, `update`, `cmds`, `view`) with visible-English labels, `auth` + `keychain.*` manifest (`0` Swift), and `VouchApp/Spec.lean` UI invariants | Links only declared Apple frameworks; `Cmd.cosignApprove` unreachable without `Host.biometricSucceeded` | `VouchApp/Gate.lean` (`#assert_all_axioms`), `check-no-swift`, `check-frameworks` |
| **`VouchOracle`** (`VouchOracle/`, `Vouch/Fuzz.lean`) | Independent, unpruned-history policy evaluator (`evalFromHistory`) and cursor-based wire codec (`oracleHandleBytes`) hammered against `VouchCore` | Imports nothing outside `Init` and itself, so it refers to no declaration of `Vouch` or `VouchCore` | `scripts/check-core`, `vouch-fuzz` (`1,000` streams + malformed-byte checks, once from a fixed seed and once seeded from the commit) |
| **`VouchJourneys`** (`VouchJourneys/`, `SPEC.md`) | One long hybrid English journey (`vouch-journeys`) run on the iOS Simulator against one `vouch-cosigner` process it spawns and reaps | Drives visible English labels only (`0` element IDs), has one driver and no mode branches, and leaves zero stray `vouch-cosigner` processes | `scripts/journeys` (`ui-tests`, strict `journey-qa --require-png`, `SPEC.md` diff against the run's) |

## Repository Layout

- `chapters/` — Drafted manuscript chapters in Markdown with byte-for-byte snippet anchors into `code/vouch/`.
- `OUTLINE.md` — Complete 19-chapter and 2-appendix book blueprint.
- `ROADMAP.md` — Canonical manuscript status table and companion tooling horizons (`LeanNative` PR #112, `lean-unique` roadmap & inspector, `winnow-lean#157`).
- `media/` — Real Vouch iOS Simulator checkpoint PNGs embedded in Chapter 7 and copied into `dist/media/`.
- `book.json` — Book metadata and chapter navigation manifest consumed by `scripts/build.mjs`.
- `code/vouch/` — Unified Lean 4 companion workspace (`VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, `VouchJourneys`), `SPEC.md` living specification, `scripts/check-core`, and `negative/check.sh`.
- `scripts/` — Zero-dependency static web-book builder (`build.mjs`), byte-for-byte snippet drift verifier (`--check` / `--sync`), mutation negative-control test (`test-build.mjs`), and print-ready stylesheet (`style.css`).
- `.github/workflows/ci.yml` & `.github/workflows/pages.yml` — CI pipeline, one sequential job on a hosted `macos-26` runner: `ci.yml` calls `LeanNative`'s reusable `ios-app.yml` at the commit `code/vouch` pins (runs today: checking Lean proofs, `sorry` freedom, the `LeanNative` pin, 34 negative controls, transitive TCB seam isolation, unit tests including RFC 4231 HMAC-SHA256 vectors, `check-fuzz-seed`, both fixed-seed and commit-SHA-seeded differential fuzzing, snippet drift and the book build on one clean tree; the Debug simulator build; the Simulator journey with strict `journey-qa --require-png`; the `SPEC.md` diff against the run's; Release simulator and unsigned device builds checked to hold no Swift; and an upload of the evidence; planned and not run in CI: AST mutation, coverage-guided fuzzing, `test-mode-check`, and `journey-media` video; `lean-sourcecheck` coverage/CRAP and `lean-bincheck` stay strictly local developer tools, not automated CI jobs; see [What CI Runs Today](ROADMAP.md#what-ci-runs-today-and-what-is-planned)) plus GitHub Pages deployment (`pages.yml`), triggered via `workflow_run` only after `CI` succeeds on `main`, to `https://posix4e.github.io/growing-verified-systems/`.

## Verify and Build

### 1. Proofs, Negative Controls, TCB Seams, Unit Tests, and Fuzzer

```sh
cd code/vouch
./scripts/check-no-sorry      # lake build, failing on any sorry warning
./scripts/check-pin           # LeanNative pinned at one commit in the lakefile, the manifest and ci.yml
./negative/check.sh
./scripts/check-core
./.lake/build/bin/vouch-test
./scripts/check-fuzz-seed
./.lake/build/bin/vouch-fuzz
git rev-parse HEAD | cut -c1-16 | xargs ./.lake/build/bin/vouch-fuzz --seed
cd ../..
```

### 2. The Journey on Real iOS Simulator Glass, Journey QA Over Its PNGs, and the Living Spec

Requires macOS with Xcode and an iOS Simulator runtime with an iPhone 17 Pro (uses the pinned `LeanNative` package fetched into `code/vouch/.lake/packages/leannative` by `lake build`). The journey has no headless mode. With the scripts CI runs:

```sh
code/vouch/scripts/journeys             # build, ui-tests on a throwaway simulator, journey-qa --require-png, SPEC.md diff
code/vouch/scripts/journeys --spec      # the same, then SPEC.md replaced by the one the run wrote
```

Evidence lands in `code/vouch/build/journey` (`journeys.json`, `SPEC.md`, `screenshots/*.png`, `journey.mp4`, `journey-qa-report.json`). Set `UI_SIMULATOR` to a simulator's UDID to use one you created instead of a throwaway one. Source coverage, CRAP, and declaration exploration run locally on demand with [`leanplusplus/lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck) (Mac Catalyst GUI or JSON CLI), outside CI.

### 3. Snippet-Verifier Negative Control, Byte-for-Byte Snippet Check, and Web-Book Build

```sh
node scripts/test-build.mjs
node scripts/build.mjs --check
node scripts/build.mjs
```

Open `dist/index.html` in a browser (or print any chapter to PDF via your browser's print dialog).
