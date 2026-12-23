# Book Outline: *Growing Verified Systems, Guided by Proofs*

**Subtitle:** *Journeys, Invariants, Unikernels, and Truthful CI in the Age of AI*

**Status:** This outline describes the planned 19-chapter book. Parts I and II (Chapters 1–9) are detailed around our working Stage 1 codebase; Parts III through V (Chapters 10–19) are intentionally light sketches until Stage 2's code exists. [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4) (uniqueness, automatic bounded stack allocation, `@[secret]`, and local in-tree `lean-bincheck`), AST mutation testing, and coverage-guided fuzzing are things later chapters will build or explore; none of them runs as an automated CI job in this repository. Source coverage, CRAP, and source exploration (`leanplusplus/lean-sourcecheck`) and binary-secrecy linting (`lean-bincheck`) are strictly local developer tools, kept out of automated CI. [ROADMAP.md](ROADMAP.md) lists what CI runs today and the Stage 1 limits in the companion code.

**Worked-Example System:** **Vouch** — a policy-enforced co-signing vault grown outside-in from English `LeanNative` journeys as an iOS app talking to a real co-signer process over a verified wire protocol, then shrinking that server into a `silo-os` unikernel with constant-time Ed25519 signing proved equal to its specification, Lean's compile-time uniqueness (`@*`/`@&`), automatic bounded stack allocation, and `@[secret]` zeroization paired with in-tree `lean-bincheck` ([`leanplusplus/lean4`](https://github.com/leanplusplus/lean4), moving Valgrind and timing oracles one level up to test the checker itself), remote attestation, and truthful CI.

---

## Part I — The New Economics of Correctness

### Chapter 1: When Code Became Free
- **Core Idea:** Freeman & Pryce's *GOOS* assumed typing code was expensive and trusted mocked unit tests to guard against human typos. AI coding agents inverted those economics: code is nearly free, while specification fidelity, attack surface, and verification honesty are scarce. Practices that used to look like NASA cosplay—formal proofs, visual QA on every commit, independent oracles, continuous fuzzing, and bare-metal unikernels—are now practical for a single engineer.
- **What We Build / Prove in Vouch:** Introduce Vouch's outside-in design and its pure rolling-window spending-limit core (`VouchCore`: `Limits`, `Request`, `Spend`, `Ledger`, `step`, and `approvals`), prove `approvals_safe` over the spends that actually leave the vault rather than internal ledger bookkeeping, and enforce `#assert_axioms` / `#assert_all_axioms` across the namespace.
- **Gates & Verification Added:** Axiom and binary-integrity gate (`#assert_all_axioms`) forbidding `sorryAx`, extra axioms, `implemented_by`, `extern`, and `unsafe`, backed by negative controls (`negative/check.sh`); `SPEC.md` generated directly from real runs; snippet drift check in CI (`build.mjs --check` + `test-build.mjs`).
- **Key Takeaways:** When agents write the implementation, your job is growing the system outside-in from crisp specifications, stating theorems over observable outputs rather than internal bookkeeping, shrinking the trusted computing base (TCB), and ensuring no test or CI check can lie.

### Chapter 2: The Three Loops: Journeys, Invariants, and Gates
- **Core Idea:** Replace GOOS's classic double loop (acceptance + mocked unit tests) with three nested verification loops shaped around the `v0 → v3.5` curve, where the inner loop adapts to the trust boundary:

| Loop | Scope & Execution | Primary Artifacts & Negative Controls |
|---|---|---|
| **1. Outer Loop** | End-to-end **English Journeys** against real processes and booted simulators + multimodal **Journey QA** | Visible-English `vouch-journeys` (iOS Simulator `ui-tests` only, and the `SPEC.md` a passing run writes) and `journey-qa` (default backend: each quoted string, number and approval/refusal word in a checkpoint's claim must be in the text macOS Vision OCR reads in that checkpoint's PNG, and in a step's claim in that step's recorded actions; a claim it cannot check fails the run; plus a text-level negative control; images are judged beyond OCR only with an external model backend). `journey-media` video is planned |
| **2. Middle Loop** | **Formal Invariants, Proof Gates, and Architecture Seams** checked on every compile | `VouchCore` and `VouchApp` (`Spec` / `CmdSpec`) theorems, `#assert_all_axioms` (`Vouch/Gate.lean` + `negative/check.sh`), `scripts/check-core`, `check-no-swift`, and `check-frameworks` |
| **3. Inner Loop (Adapts by Layer)** | **UI & apps (Part II):** differential fuzzing (CI) and local source coverage & Cognitive CRAP (kept out of CI). **Kernels, unikernels & crypto (Parts III–IV):** extends through Lean's `@*`/bounded-stack/`@[secret]` contracts, pinned toolchains, and local `lean-bincheck` inspection | CI today: independent `VouchOracle` + fixed-seed & commit-SHA-seeded SplitMix64 `vouch-fuzz`, `vouch-test` (incl. RFC 4231 HMAC-SHA256 vectors). Local developer tools only (not automated CI jobs): `leanplusplus/lean-sourcecheck` branch coverage & Cognitive CRAP, and in-tree `lean-bincheck`. Planned: AST mutation, coverage-guided fuzzing, `@*`/bounded-stack/`@[secret]` lowering, and pinned bare-metal toolchains |
- **What We Build / Prove in Vouch:** Map Vouch's three loops onto the five clean TCB seams in `code/vouch/` (`VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, `VouchJourneys`) and concrete targets (`vouch-journeys` on iOS Simulator `ui-tests` + `journey-qa` + the `SPEC.md` diff, `Vouch.Gate`, `scripts/check-core`, and `vouch-fuzz`), keeping `lean-sourcecheck` coverage and CRAP strictly local.
- **Gates & Verification Added:** Separate the seconds-long proof, unit and fuzz gates from the minutes-long Simulator glass run of the journeys, without mocking the core in either and without a second, headless driver for the journeys.
- **Key Takeaways:** Never mock your own core; push nondeterminism to thin edges and verify the edges against real processes; match inner-loop depth to the trust boundary.

### Chapter 3: Keep Specs Clean, Shrink the TCB First
- **Core Idea:** Complexity did not disappear when code became cheap—it moved upward into prompts, specs, journeys, and invariants, and downward into bloated stacks and dependencies. Prune both your spec layer and your trusted computing base (TCB) first: delete before you prove.
- **What We Build / Prove in Vouch:** Keep Vouch's prompts, journeys, and observable `approvals_safe` invariant small and legible, and define Vouch's five seams inside one workspace (`code/vouch/`): `VouchCore` (zero I/O, zero UI imports, pure policy + `ByteArray → ByteArray` wire codec + RFC 2104 HMAC-SHA256), `VouchCosigner` (~90-line localhost TCP wrapper around `handleBytes`, ready to lift onto bare metal), `VouchApp` (`Model`, `Msg`, `update`, `view`, `cmds` rendered by `LeanNative`'s shared Objective-C UIKit shell with zero per-app Swift), `VouchOracle` (independent reference implementation importing nothing outside `Init` and itself), and `VouchJourneys` (end-to-end verification).
- **Gates & Verification Added:** Manifest capability checks (`check-no-swift`, `check-frameworks`) and import-closure seam enforcement (`scripts/check-core` verifying `VouchCore` imports zero UI/IO and `VouchOracle` shares zero policy helpers with `VouchCore`).
- **Key Takeaways:** The easiest invariant to prove and the cleanest spec for a teammate or an AI agent to follow is the layer you deleted.

---

## Part II — Growing the iOS App End to End (`Vouch` on LeanNative)

### Chapter 4: The Walking Skeleton
- **Core Idea:** Following GOOS, grow a minimal vertical slice from the outside in on day one—starting from a failing hybrid English Journey before adding features—so `v3` begins on rails instead of sprawling into a bloated `v2`, keeping the inner loop source-level (letting iOS be iOS) while locking together the UI shell, wire protocol, real external co-signer process, UI and domain proofs, differential fuzzer, and CI pipeline immediately.
- **What We Build / Prove in Vouch:** Start from Vouch's first failing English Journey (*Alice creates a vault and co-signs her first spend behind Face ID*); wire `VouchApp` (with visible-English UI labels and `auth` + `keychain` manifest) over `VouchCore/Wire.lean` (`handleBytes`, canonical LEB128, one-shot `configure`, and RFC 2104 HMAC-SHA256 approval tags verified by `VouchApp`) to a real spawned `vouch-cosigner` TCP process (`VouchCosigner/Main.lean`); prove wire round-trips (`decodeReq_encodeReq`, `decodeResp_encodeResp`), wire/byte stream safety (`wire_approvals_safe`, `bytes_approvals_safe`), and `LeanNative.Spec` / `CmdSpec` UI invariants (`VouchApp/Spec.lean`: `cosigner_cmd_requires_biometric` on `Host.biometricSucceeded` with the impure `perform` host boundary explicitly named as trusted, `view_sat`, `reachable_spends_safe` on the UI's own verified spends, and `coupled_spends_safe` on the `(UI, co-signer)` pair); and hammer `VouchCore` against independent `VouchOracle` via fixed-seed and commit-seeded `vouch-fuzz`.
- **Gates & Verification Added:** `vouch-journeys` on the iOS Simulator against a real `vouch-cosigner` process (with the `SPEC.md` diff), `scripts/check-core`, `#assert_all_axioms` across `VouchCore` and pure `VouchApp` (with `negative/check.sh`), and deterministic `vouch-fuzz` equivalence.
- **Key Takeaways:** Growing outside-in from an English Journey forces honest process and wire boundaries on day one, while day-one proof and oracle gates prevent architectural drift as features arrive.

### Chapter 5: One Model, Native Glass: The LeanNative App
- **Core Idea:** Build real UIKit / Mac Catalyst interfaces in pure Lean 4 via the Elm architecture (`Html Msg`, typed `Host` responses, and `perform` effects), where the shared UIKit shell exposes visible English labels to VoiceOver and UI drivers automatically, and manifest-declared capabilities (`auth`, `keychain`) bound what the binary can link while letting iOS be iOS.
- **What We Build / Prove in Vouch:** Complete Vouch's iOS screens: vault setup, rolling-window policy editor, signing request review, live window and lifetime budget readouts, approval history, and refusal diagnostics, backed by Keychain + Face ID with zero per-app Swift and zero `Ids.lean` test-identifier boilerplate.
- **Gates & Verification Added:** Shell grammar check, `check-no-swift`, and `check-frameworks` asserting the built `.app` links only declared Apple frameworks.
- **Key Takeaways:** Typed views eliminate dead buttons and unhandled UI events by construction; visible-English accessibility labels and declarative manifests keep both tests and platform surface area clean.

### Chapter 6: Proving What Must Never Break
- **Core Idea:** State application-level invariants (`Spec` / `CmdSpec`) that link framework guarantees (`Html.advertises_iff`, `Spec.reachable_inv`, `CmdSpec.reachable_inv`, `CmdSpec.trace_origin`) to domain safety rules—and enforce module boundaries in scripts so future edits cannot bypass them.
- **What We Build / Prove in Vouch:** Prove across all arbitrary user and host interleavings that no UI interaction or host callback can emit a co-signer request without a matching Face ID approval, dispatch an invalid view handler, or record approvals violating `VouchCore.Safe`; enforce import-closure boundaries (`scripts/check-core`) and binary-integrity checks (`#assert_all_axioms`).
- **Gates & Verification Added:** Build-failing `#assert_all_axioms` gate (`Vouch/Gate.lean`) rejecting `sorryAx`, custom axioms, `implemented_by`, `extern`, and `unsafe`; `negative/check.sh`; and `scripts/check-core`.
- **Key Takeaways:** Invariants guard *future edits* across every reachable session; import-closure and axiom gates close the escape hatches around the proofs.

### Chapter 7: English Journeys and Journey QA
- **Core Idea:** Why Cucumber/Gherkin failed (untyped regex glue divorced from domain types) and why raw UI driver scripts rot (`Ids.lean` camelCase clutter, manual `waitUntil` polling closures, and silent visual glitches); how teaching `LeanNative`'s UIKit shell VoiceOver labels lets a hybrid inline English + Visible-English Lean 4 `do`-DSL (`journey "..." "story" (slug := "...") where`, `step "English claim" do`, `enter ... into ...`, `click`, `see ... is ...`, `checkpoint`, `themedCheckpoint`) speak in terms of what a person sees on screen; why a few long journeys against one shared fixture beat many short ones, and why they run on the Simulator only, with no headless twin (Winnow: 14 Simulator journeys over 3 shards in 24 min 07 s of CI wall time became 5 unsharded in 11 min 06 s in [winnow-lean #177](https://github.com/winnowwallet/winnow-lean/pull/177); [#178](https://github.com/winnowwallet/winnow-lean/pull/178) then removed the headless mode and measured 79.8% of branches with the Simulator journeys and 77.2% without); the `SPEC.md` a passing Simulator run writes; how `framework/native/ci/journey-qa --backend heuristic` checks each claim's quoted text and numbers against that claim's own evidence (for a checkpoint, the text Vision OCR reads in its PNG; for a step, its recorded actions), fails closed on a claim it cannot check, and runs three sabotaged negative controls on every run; and why source coverage stays a local diagnostic instead of a CI gate.
- **What We Build / Prove in Vouch:** Consolidate Vouch's four journeys into one seven-step journey in `VouchJourneys/Main.lean` against one shared `vouch-cosigner` process—vault creation and Face ID co-signing, rolling-window burst refusal, policy refusals (`zeroAmount`, `blockMovedBackward`, `exceedsPerRequest`), window expiry under the non-resetting lifetime ceiling, and failing closed when `vouch-cosigner` is killed—run by `scripts/journeys` on the Simulator only (the headless mode removed), with cancelled Face ID moved to `vouch-test` and `cosigner_cmd_requires_biometric`; producing `SPEC.md`, `journeys.json`, PNG checkpoints (light and dark), the recording, and strict `journey-qa` reports, plus documenting the local coverage measurement and why coverage stays out of CI.
- **Gates & Verification Added:** Visible-English accessibility resolution through `LNDriver`, the diff of `SPEC.md` against the one the passing Simulator run wrote, fail-closed co-signer loss on glass, and strict `journey-qa` (`--require-png`, no `--allow-unjudged`) on the Simulator bundle; its negative control (a counterfactual claim, a hollow step, a fluent false claim) must fail on every run.
- **Key Takeaways:** One hybrid English Journey yields three CI artifacts—a run on Simulator glass, `SPEC.md` living documentation, and a strict `journey-qa` audit; fewer, longer journeys with one driver are faster and say more than many short ones with a headless twin; local coverage shows the journey reaches screen and socket code no unit suite enters, without turning coverage into a gameable CI tax; a checkpoint claim can only name what is on that screen, because OCR is the evidence; images are judged beyond OCR only with an external model backend.

### Chapter 8: Pretty Tests, Coverage, and CRAP
- **Core Idea:** Focused domain tests (`vouch-test --spec`) and end-to-end journeys (the `SPEC.md` a passing Simulator run writes) should both read like crisp specifications. When you want to inspect uncovered branches, McCabe/Cognitive CRAP hotspots, or AST mutants, reach for a **local human/agent diagnostic tool** ([`leanplusplus/lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck): LeanNative Mac Catalyst GUI for humans, JSON CLI for agents)—and keep coverage and CRAP **deliberately out of CI** so neither humans nor coding agents optimize the metric instead of correctness.
- **What We Build / Prove in Vouch:** Run `lean-sourcecheck` locally against `code/vouch/` to explore declarations, measure source-level branch coverage (including the co-signer process), inspect Cognitive CRAP hotspots, and run AST mutation experiments to verify the harness catches subtle off-by-one and window-boundary mutants.
- **Gates & Verification Added:** `SPEC.md` up-to-date diff check in CI. Coverage, Cognitive CRAP, and source exploration remain intentionally local-only—never CI gates.
- **Key Takeaways:** High Cognitive CRAP means "simplify the architecture," not "write filler unit tests"—and keeping coverage/CRAP out of CI prevents Goodhart's law and avoids double-building in pipelines.

### Chapter 9: Independent Oracles, Fuzzing, and Legacy `v1` to `v3`
- **Core Idea:** When generating code is cheap, write *two* completely independent implementations—a dead-simple oracle (`VouchOracle`) and the production engine (`VouchCore`)—sharing zero helpers, and hammer them together with differential and coverage-guided fuzzing. Stage 1 already builds an independent `VouchOracle` (unpruned history, window-floor intervals, independent pure-functional HMAC-SHA256) and runs `vouch-fuzz` both with a fixed seed and seeded from the commit SHA in CI; this chapter adds coverage-guided mutation, delta-debugging minimization, and corpus replay—and applies the same differential-oracle idea to brownfield legacy migrations (`v1 → v3`), using **Winnow → `winnow-lean`** as the concrete case study: LLM-assisted spec drafting, running the legacy `v1` app as a temporary differential oracle with an explicit divergence allowlist for intentional bug fixes, and ruthless human pruning.
- **What We Build / Prove in Vouch & Winnow:** Extend Stage 1's independent `VouchOracle` (enforced by `scripts/check-core`) and commit-SHA-seeded `vouch-fuzz` with coverage-guided mutation, delta-debugging minimization, and corpus replay across multi-window spend bursts and malformed wire bytes, and walk through **Winnow → `winnow-lean`** showing how candidate journeys and invariants were drafted, checked against legacy `v1`, and pruned into clean `v3` Lean modules.
- **Gates & Verification Added:** Oracle import gate (`scripts/check-core`), `vouch-fuzz` differential equivalence gate, fixed-iteration commit-seeded CI fuzz run, corpus regression replay, and legacy-adapter retirement checks so temporary migration glue cannot linger.
- **Key Takeaways:** Differential fuzzing against an independent oracle catches parser and spec bugs that self-consistent unit tests miss—and treating legacy `v1` as a temporary oracle while humans prune the drafted spec lets teams jump straight to `v3` without copying `v1`'s scars.

---

## Part III — Shrinking the Server into a Unikernel (`Vouch` on `silo-os`)

*Parts III through V are intentionally light sketches until Stage 2's code exists. This is where the inner loop extends through the compiler—taking advantage of Lean's compile-time uniqueness (`@*`/`@&`), automatic bounded stack allocation, and `@[secret]` zeroization/constant-time lowering alongside pinned freestanding toolchains and in-tree `lean-bincheck` ([`leanplusplus/lean4`](https://github.com/leanplusplus/lean4)) so the compiled machine code stays faithful to the readable Lean source.*

### Chapter 10: Deleting the Operating System
Lift `VouchCore.Wire.handleBytes` (`ByteArray → ByteArray`) unchanged onto a `silo-os` Lean unikernel backed by `Mini/`, deleting Linux, libc, and POSIX sockets underneath the co-signer. Use Lean's single-ownership (`@*`/`@&`) and automatic bounded stack allocation alongside pinned freestanding toolchains and post-link x86-64/ARM64 binary checks so what you read in Lean matches what executes on bare metal.

### Chapter 11: Drivers Against a Lying Machine
Write `virtio-mmio`, `vsock`, and attestation drivers in Lean tested in hosted memory against adversarial devices that corrupt rings, forge lengths, or stall, while differential-fuzzing `Mini/`'s formal interpreter against its compiled C as compiler evidence (not a proof) and inspecting the compiled binary layout.

### Chapter 12: Remote Attestation and Measuring What Ships
Build reproducible Nitro/TDX enclave images whose pinned sources, compiler invocations, and boot command lines determine cryptographic PCR measurements, and verify the attestation document offline inside `VouchApp` before trusting the co-signer.

### Chapter 13: Beyond Enclaves: Bare-Metal Devices and Physical Proof
Extend the same no-Linux Lean architecture to dedicated bare-metal Pixel 9 Pro devices (`tricorder` and `silo-el2` at ARM64 EL2) and multi-cloud Proof-of-Geography anchors (`pog-silo-anchor`, `pog-tdx-anchor`), pairing each target with explicit hardware-boundary threat models (`THREAT_MODEL.md`, `RISK.md`).

---

## Part IV — Formal Methods Against Side Channels

### Chapter 14: Upgrading to Ed25519: Clean Spec vs. Constant-Time Code
Replace Vouch's Stage 1 shared-key HMAC-SHA256 approval tag with a separately written Ed25519 mathematical specification (`Spec`) and a branchless constant-time implementation on machine words (`Ct`) written with Lean's `@*`/`@&` ownership and `@[secret]` contracts (which erase before the kernel so equivalence proofs stay on plain Lean types), differential-fuzz them, prove them functionally equal, wire signature verification into `VouchApp`, and delete the unproved fast path.

### Chapter 15: Four Approaches Against Timing Leaks and Secret Residue
Compare four assurance approaches head-to-head: Lean's `@*`/`@&` ownership, automatic bounded stack allocation, and `@[secret]` constant-time lowering with DSE-surviving wipes; local post-link inspection via in-tree `lean-bincheck` (`Lean.Compiler.BinCheck` in [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4), an early unproved linter kept as a local developer tool rather than an automated CI job in this repo); upstream Valgrind/`dudect`/sentinel oracles testing the checker itself; and manual C/assembly. Together, Lean's compiler contracts and local binary checks keep binaries faithful to readable source without per-app Valgrind, while documenting hardware-only residuals explicitly.

---

## Part V — Truthful CI and Keeping Specs Clean

### Chapter 16: Truthful CI: Negative Controls and Tamper-Evident Evidence
Make CI incapable of lying: prove Release builds ignore `E2E` test flags while Debug builds obey them (`test-mode-check`), hash screenshots, logs, and tested commit SHAs into tamper-evident provenance manifests (`export-evidence`), and pin reusable workflows by commit SHA.

### Chapter 17: Fast, Cheap, Honest Pipelines
Keep CI fast enough that nobody bypasses it without weakening checks: run one sequential `macos-26` job with one checkout, one clean Lean build, unsharded long journeys, and PR-safe caches—grounded in Vouch's `ci.yml` and Winnow's speedup in [winnow-lean #177](https://github.com/winnowwallet/winnow-lean/pull/177)—alongside `0.0.<PR>` preview builds. Keeping coverage instrumentation out of CI eliminates double builds, extra caches, and Release cleanliness scans.

### Chapter 18: Running Real Hardware and Enclaves in CI
Run self-hosted macOS KVM runners and QEMU-emulated Nitro enclaves (`vhost-vsock`) safely once hosted runners hit limits, isolating untrusted fork PRs back to hosted runners and catching silent enclave or VM host failures early with pre-flight diagnostics.

### Chapter 19: Working with AI Agents Without Rotting Your Specs
Close the loop on Part I by showing how to keep `v3.5` golden over time: pruning prompts, specs, journeys, and invariants so entropy does not recreate `v2` bloat, walking through concrete agent shortcuts Vouch's harness caught and missed, explaining why keeping coverage and CRAP out of CI avoids handing agents a gameable metric, and drawing a clear line around what humans still own.

---

## Appendices

- **Appendix A: Just Enough Lean 4 in 15 Minutes** — Compact reader's guide to inductive types, structures, pattern matching, `Prop` vs. `Bool`, `omega`/`simp`/`cases`/`induction`, and reading theorem signatures without getting lost in mathlib.
- **Appendix B: The Verification Checklist: Day 1 to Release** — Concrete day-1, pre-merge, and pre-release gates across UI apps, legacy `v1 → v3` migrations, bare-metal unikernels, truthful CI, and spec hygiene, including the planned two-level secret-handling split (Lean's `@*`/bounded-stack/`@[secret]` contracts + in-tree `lean-bincheck` in [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4) vs. 3-oracle Valgrind/`dudect`/sentinel verification inside the checker's own CI, plus explicit hardware residuals).
