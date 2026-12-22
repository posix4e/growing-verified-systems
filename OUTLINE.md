# Book Outline: *Growing Verified Systems, Guided by Proofs*

**Subtitle:** *Journeys, Invariants, Unikernels, and Truthful CI in the Age of AI*

**Status:** This outline describes the planned book. In-tree `lean-bincheck` (shipped in `leanplusplus/lean4`), AST mutation testing, and coverage-guided fuzzing are things later chapters will build or wire in; none of them runs in this repository or its CI today. Source coverage, CRAP, and source exploration (`leanplusplus/lean-sourcecheck`) are strictly local human/agent diagnostic tools and are deliberately kept out of CI. [ROADMAP.md](ROADMAP.md) lists what CI runs today and the known gaps in the companion code.

**Worked-Example System:** **Vouch** — a policy-enforced co-signing vault grown outside-in from English `LeanNative` journeys as an iOS app talking to a real co-signer process over a verified wire protocol, then shrinking that server into a `silo-os` unikernel with constant-time Ed25519 signing proved equal to its specification, a two-level side-channel architecture pairing `@[secret]`/`@*` with standalone `lean-bincheck` (`Lean → C → Asm → Lean` with Intel DOIT / ARMv8.4 DIT opcode allowlists, zero per-app Valgrind needed, and a 3-oracle meta-verification suite testing `lean-bincheck` itself), remote attestation, and truthful CI.

---

## Part I — The New Economics of Correctness

### Chapter 1: When Code Became Free
- **Core Idea:** Freeman & Pryce's *GOOS* assumed typing code was expensive and trusted mocked unit tests to guard against human typos. AI coding agents inverted those economics: code is nearly free, while specification fidelity, attack surface, and verification honesty are scarce. Practices that used to look like NASA cosplay—formal proofs, visual QA on every commit, independent oracles, continuous fuzzing, and bare-metal unikernels—are now practical for a single engineer.
- **What We Build / Prove in Vouch:** Introduce Vouch's outside-in design and its pure rolling-window spending-limit core (`VouchCore`: `Limits`, `Request`, `Spend`, `Ledger`, `step`, and `approvals`), prove `approvals_safe` over the spends that actually leave the vault rather than internal ledger bookkeeping, and enforce `#assert_axioms` / `#assert_all_axioms` across the namespace.
- **Gates & Verification Added:** Axiom and binary-integrity gate (`#assert_all_axioms`) forbidding `sorryAx`, extra axioms, `implemented_by`, `extern`, and `unsafe`, backed by negative controls (`negative/check.sh`); `SPEC.md` generated directly from real runs; snippet drift check in CI (`build.mjs --check` + `test-build.mjs`).
- **Key Takeaways:** When agents write the implementation, your job is growing the system outside-in from crisp specifications, stating theorems over observable outputs rather than internal bookkeeping, shrinking the trusted computing base (TCB), and ensuring no test or CI check can lie.

### Chapter 2: The Three Loops: Journeys, Invariants, and Gates
- **Core Idea:** Replace GOOS's classic double loop (acceptance + mocked unit tests) with three nested verification loops:

| Loop | Scope & Execution | Primary Artifacts & Negative Controls |
|---|---|---|
| **1. Outer Loop** | End-to-end **English Journeys** against real processes and booted simulators + multimodal **Journey QA** | Visible-English `vouch-journeys` (iOS Simulator `ui-tests` only, and the `SPEC.md` a passing run writes) and `journey-qa` (default backend: each quoted string, number and approval/refusal word in a checkpoint's claim must be in the text macOS Vision OCR reads in that checkpoint's PNG, and in a step's claim in that step's recorded actions; a claim it cannot check fails the run; plus a text-level negative control; images are judged beyond OCR only with an external model backend). `journey-media` video is planned |
| **2. Middle Loop** | **Formal Invariants, Proof Gates, and Architecture Seams** checked on every compile | `VouchCore` and `VouchApp` (`Spec` / `CmdSpec`) theorems, `#assert_all_axioms` (`Vouch/Gate.lean` + `negative/check.sh`), `scripts/check-core`, `check-no-swift`, and `check-frameworks` |
| **3. Inner Loop** | **Differential Fuzzing** against a second implementation (CI); **Source Coverage & Cognitive CRAP** (local only); planned: coverage-guided fuzzing and `lean-bincheck` | CI today: `VouchOracle` + deterministic fixed-seed SplitMix64 `vouch-fuzz`, `vouch-test`. Local on-demand only (kept out of CI): `leanplusplus/lean-sourcecheck` branch coverage, Cognitive CRAP, and declaration exploration. Planned: AST mutation and in-tree `lean-bincheck` negative controls |
- **What We Build / Prove in Vouch:** Map Vouch's three loops onto the five clean TCB seams in `code/vouch/` (`VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, `VouchJourneys`) and concrete targets (`vouch-journeys` on iOS Simulator `ui-tests` + `journey-qa` + the `SPEC.md` diff, `Vouch.Gate`, `scripts/check-core`, and `vouch-fuzz`), keeping `lean-sourcecheck` coverage and CRAP strictly local.
- **Gates & Verification Added:** Separate the seconds-long proof, unit and fuzz gates from the minutes-long Simulator glass run of the journeys, without mocking the core in either and without a second, headless driver for the journeys.
- **Key Takeaways:** Never mock your own core; push nondeterminism to thin edges and verify the edges against real processes.

### Chapter 3: Shrink the Trusted Computing Base First
- **Core Idea:** The cheapest bug to fix and the easiest theorem to prove is the layer you deleted. Cheap code generation makes building clean, minimal runtimes viable instead of importing megabytes of OS, framework, and wrapper glue.
- **What We Build / Prove in Vouch:** Define Vouch's five seams inside one workspace (`code/vouch/`): `VouchCore` (zero I/O, zero UI imports, pure policy + `ByteArray → ByteArray` wire codec), `VouchCosigner` (~50-line localhost TCP wrapper around `handleBytes`, ready to lift onto bare metal), `VouchApp` (`Model`, `Msg`, `update`, `view`, `cmds` rendered by `LeanNative`'s shared Objective-C UIKit shell with zero per-app Swift), `VouchOracle` (second reference implementation importing nothing from `VouchCore`), and `VouchJourneys` (end-to-end verification).
- **Gates & Verification Added:** Manifest capability checks (`check-no-swift`, `check-frameworks`) and import-closure seam enforcement (`scripts/check-core` verifying `VouchCore` imports zero UI/IO and `VouchOracle` shares zero policy helpers with `VouchCore`).
- **Key Takeaways:** A small TCB makes formal verification, side-channel auditing, and deterministic testing tractable.

---

## Part II — Growing the iOS App End to End (`Vouch` on LeanNative)

### Chapter 4: The Walking Skeleton
- **Core Idea:** Following GOOS, grow a minimal vertical slice from the outside in on day one—starting from a failing hybrid English Journey before adding features—so the UI shell, wire protocol, real external co-signer process, UI and domain proofs, differential fuzzer, and CI pipeline lock together immediately.
- **What We Build / Prove in Vouch:** Start from Vouch's first failing English Journey (*Alice creates a vault and co-signs her first spend behind Face ID*); wire `VouchApp` (with visible-English UI labels and `auth` + `keychain` manifest) over `VouchCore/Wire.lean` (`handleBytes`) to a real spawned `vouch-cosigner` TCP process (`VouchCosigner/Main.lean`); prove wire round-trips (`decodeReq_encodeReq`, `decodeResp_encodeResp`) and `LeanNative.Spec` / `CmdSpec` UI invariants (`VouchApp/Spec.lean`: no spend command reaches the co-signer unless Face ID succeeded for that request, every view handler satisfies `Html.Sat`, and reachable `approvedSpends` satisfy `Safe`); and hammer `VouchCore` against `VouchOracle` via `vouch-fuzz`.
- **Gates & Verification Added:** `vouch-journeys` on the iOS Simulator against a real `vouch-cosigner` process (with the `SPEC.md` diff), `scripts/check-core`, `#assert_all_axioms` across `VouchCore` and pure `VouchApp` (with `negative/check.sh`), and deterministic `vouch-fuzz` equivalence.
- **Key Takeaways:** Growing outside-in from an English Journey forces honest process and wire boundaries on day one, while day-one proof and oracle gates prevent architectural drift as features arrive.

### Chapter 5: One Model, Native Glass: The LeanNative App
- **Core Idea:** Build real UIKit / Mac Catalyst interfaces in pure Lean 4 via the Elm architecture (`Html Msg`, typed `Host` responses, and `perform` effects), where the shared UIKit shell exposes visible English labels to VoiceOver and UI drivers automatically, and manifest-declared capabilities (`auth`, `keychain`) bound what the binary can link.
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

### Chapter 9: Independent Oracles and Fuzzing
- **Core Idea:** When generating code is cheap, write *two* completely independent implementations—a dead-simple oracle (`VouchOracle`) and the production engine (`VouchCore`)—sharing zero helpers, and hammer them together with coverage-guided and differential fuzzing. Today's `VouchOracle` copies parts of the core's logic and `vouch-fuzz` runs one fixed seed; this chapter has to close both gaps.
- **What We Build / Prove in Vouch:** Inspect `VouchOracle` (enforced by `scripts/check-core` to import zero policy or wire helpers from `VouchCore`), wire deterministic SplitMix64 differential and coverage-guided fuzzing (`vouch-fuzz`) across multi-window spend bursts and malformed wire byte slices, and add delta-debugging minimization and commit-SHA-seeded CI runs.
- **Gates & Verification Added:** Oracle import gate (`scripts/check-core`), `vouch-fuzz` differential equivalence gate, fixed-iteration commit-seeded CI fuzz run, and corpus regression replay.
- **Key Takeaways:** Differential fuzzing against an independently written oracle catches whole classes of bugs—especially wire framing mismatches and subtle spec misreadings—that self-consistent unit tests miss.

---

## Part III — Shrinking the Server into a Unikernel (`Vouch` on `silo-os`)

### Chapter 10: Deleting the Operating System
- **Core Idea:** Replace Vouch's hosted `vouch-cosigner` TCP wrapper (OS, libc, POSIX sockets, package dependencies) with a `silo-os` Lean unikernel: lifting `VouchCore.Wire.handleBytes` (`ByteArray → ByteArray`) unchanged onto bare metal where every host byte is parsed in Lean, and the minimal runtime replaces hand-written C with `Mini/`—a small typed language embedded as Lean data.
- **What We Build / Prove in Vouch:** Port Vouch's co-signer service untouched onto `silo-os`, inspect the boot stub and minimal runtime boundary, and measure the reduction in compiled image size and attack surface.
- **Gates & Verification Added:** Unikernel build check (`build-bare`), image-contents audit, and identical journey behavior across hosted TCP and unikernel runtimes.
- **Key Takeaways:** Because `VouchCore` was isolated behind `ByteArray → ByteArray` (`handleBytes`) and enforced by `check-core` on day one, switching from a hosted process to a bare-metal enclave changes only the 50-line transport shell.

### Chapter 11: Drivers Against a Lying Machine
- **Core Idea:** Hardware and hypervisors can lie. Write virtio-mmio, vsock, and attestation drivers in Lean, test them in hosted memory against adversarial devices that corrupt rings, forge lengths, or stall, and differential-fuzz the `Mini/` runtime interpreter against its printed and compiled C.
- **What We Build / Prove in Vouch:** Add `DriverTest`-style adversarial host tests for Vouch's vsock framing and NSM requests, plus bounded-connection proofs and `Mini/` allocator/number proofs + differential fuzzer (`fuzz-alloc`).
- **Gates & Verification Added:** Lying-device driver suite, `Mini/` interpreter vs compiled C fuzzer, and QEMU boot + memory-protection tests (`check-protection`).
- **Key Takeaways:** Differential fuzzing `Mini/`'s formal interpreter against compiled C tests your C compiler against your Lean proofs on every input the fuzzer reaches. It is evidence about the compiler, not a proof.

### Chapter 12: Remote Attestation and Measuring What Ships
- **Core Idea:** An enclave is only trustworthy if the client verifies *what exact code* is running inside it. Build reproducible `.bzImage` / `.eif` / TDX images whose pinned dependencies and boot command line enter the cryptographic measurements (PCRs), and verify the attestation document inside Vouch's iOS app before trusting the co-signer.
- **What We Build / Prove in Vouch:** Have Vouch's unikernel answer `attest(nonce)` via the Nitro Secure Module (`/dev/nsm`), and have `VouchApp` verify the certificate chain, nonce, PCRs, and public key binding offline.
- **Gates & Verification Added:** Reproducible measurement verification and end-to-end attestation journey against a QEMU-emulated Nitro enclave.
- **Key Takeaways:** Pinning inputs in the build manifest turns a git commit into a cryptographic measurement a user's phone can verify.

### Chapter 13: Beyond Enclaves: Bare-Metal Devices and Physical Proof
- **Core Idea:** Once a system is a self-contained Lean unikernel with no Linux or libc, the exact same architecture reaches unexpected targets: a dedicated bare-metal phone signer (like `tricorder` on a Pixel 9 Pro XL with no Android) and multi-cloud Proof-of-Geography anchors (`pog-silo-anchor`, `pog-tdx-anchor`) that turn speed-of-light RTT and `O(K³)` Byzantine spherical geometry into unforgeable location proofs.
- **What We Build / Prove in Vouch:** Case-study walkthrough comparing Vouch's Nitro co-signer with a bare-metal override-key phone signer and PoG's TDX/Nitro anchor unikernels.
- **Gates & Verification Added:** Hardware-boundary threat modeling (`THREAT_MODEL.md`, `RISK.md`) mapping every promise to the specific proof, fuzzer, or hardware assumption behind it.
- **Key Takeaways:** Small surface area compounds: one Lean runtime and driver core can target cloud enclaves, consumer hardware, and multi-cloud verification anchors.

---

## Part IV — Formal Methods Against Side Channels

### Chapter 14: Upgrading to Ed25519: Clean Spec vs. Constant-Time Code
- **Core Idea:** Upgrade Vouch from its unkeyed display-hash stub to real asymmetric Ed25519 signing—without trusting an opaque C crypto library. Write two implementations sharing zero code: a readable mathematical specification (`Spec`) and a branchless constant-time implementation on machine words (`Ct`), differential-fuzz them, prove them functionally equal, and **delete the unproved fast path**.
- **What We Build / Prove in Vouch:** Implement Vouch's clean-room Ed25519 spec and constant-time Ed25519 signer, prove roundtrip/functional equivalence theorems, and wire `verify` into `VouchApp`.
- **Gates & Verification Added:** Spec-vs-CT differential fuzzer + equivalence proof gate + signature self-check before a signature leaves the signer.
- **Key Takeaways:** Proving constant-time code equal to a textbook spec gives you confidence in both correctness and simplicity without maintaining two production paths.

### Chapter 15: Four Approaches Against Timing Leaks and Secret Residue
- **Core Idea:** Timing side channels and secret memory residue survive careless abstractions and optimizing compilers, because whether a secret alters cycle timing or lingers on the stack is ultimately a property of linked machine code running on real silicon. Compare the **four assurance approaches** head-to-head, then land cleanly on the **Tool-vs-Oracle Split**: apps run `@[secret]`/`@*` + standalone `lean-bincheck` (`Lean → C → Asm → Lean` with Intel DOIT / ARMv8.4 DIT opcode allowlists — **no per-app Valgrind or `dudect` required**), while Valgrind, per-CPU-stepping `dudect`, and runtime stack/heap sentinel canary probes move **one level up** as independent meta-oracles testing `lean-bincheck` itself:

| Approach | Where It Operates & Coverage | What It Uniquely Catches | Blind Spots & Role in the Architecture |
|---|---|---|---|
| **1. Pure Lean (`Ct = Spec` proofs + `@[secret]` / `@*` unique-ownership contracts & `Mini/Constant` IR)** | Lean kernel + compiler LCNF `.mono` / IR *before* `.c` is emitted; universal across **all** inputs | Functional discrepancies vs. textbook math; secret-dependent source branches, `Nat` allocations, divisions, and `m_rc > 1` reference-count sharing that blocks deterministic in-place zeroization | Blind to downstream Clang `-O3` passes, Xcode build-flag regressions (`-DNDEBUG`), linkers, and silicon microarchitecture; **runs in every app build** alongside `lean-bincheck` |
| **2. Standalone `lean-bincheck` (`Lean → C → Asm → Lean` post-link binary lifting + Intel DOIT / ARMv8.4 DIT allowlist)** | Linked x86-64 ELF and iOS/macOS ARM64 Mach-O machine bytes lifted back into Lean across **all** paths of a specific build | **Tier 1 (fast PR gate):** non-DOIT/DIT opcodes (`div`/`idiv`/`udiv`/`sdiv`, `lock`/atomics, SSE/AVX/NEON) on secret operands, secret branches/addresses (including rare `2^-224` carry edges), Clang `-O3` DSE-deleted `memset` wipes before `free`, unwiped `%rsp`/`sp` stack spills, and missing `-DNDEBUG` asserts; **Tier 2 (opt-in/release):** kernel binary equivalence proofs | Stops at the ISA contract: cannot rule out in software alone a hypervisor/OS dropping `DOITM`/`PSTATE.DIT`, GoFetch/DMP data prefetchers, or Hertzbleed frequency scaling; **replaces per-app Valgrind and `dudect`** |
| **3. Dynamic binary & silicon meta-oracles (`Valgrind` mutation corpus + per-stepping `dudect` + runtime stack/heap sentinel probe)** | Executed traces, real CPU steppings, and live popped stack frames / pre-free heap chunks | **Testing `lean-bincheck` itself (3-oracle CI):** catches lifter taint bugs (`lean-bincheck = CLEAN` and `Valgrind = LEAK`), certifies Intel DOIT / ARMv8.4 DIT allowlists once per CPU stepping via `dudect`, and detects any secret sentinel bytes surviving past `ret` or `free` | Sees *only* executed paths and input distributions (missing `2^-224` edges), Valgrind does not exist on iOS/macOS ARM64, and timing rigs are noisy per app; **moves one level up into `lean-bincheck`'s own CI** |
| **4. Manual techniques (hand-audited C / inline assembly like `libsecp256k1`, `asm volatile` barriers, `objdump -d`)** | Hand-authored C / assembly source and manual disassembly inspection per target ABI | Direct control over registers, flag masks, and `asm volatile` optimization barriers without building an ISA lifter | Fragile manual re-auditing on every compiler upgrade or flag change; creates a verification gap between hand-written C/asm and Lean kernel proofs unless formally lifted |

- **What We Build / Prove in Vouch:** Enforce `@[secret]` / `@*` unique-ownership contracts and `Mini/Constant` static taint checks before C emission, emit `.secret.json`, and run standalone `lean-bincheck` across Vouch's shipped ARM64 Mach-O and enclave x86-64 ELF binaries (Tier 1 fast PR gate enforcing Intel DOIT / ARMv8.4 DIT opcode allowlists, branch/address taint, `%rsp`/`sp` stack-spill checks, `-O3` DSE wipe-store verification, and `-DNDEBUG` hygiene; Tier 2 opt-in/release kernel equivalence proofs), backed one level up by `lean-bincheck`'s 3-oracle self-verification CI (`Valgrind` mutation corpus, per-CPU-stepping `dudect`, and runtime stack/heap sentinel probes) plus explicit hardware-residual boundaries (`DOITM`/`PSTATE.DIT` drop, GoFetch/DMP, Hertzbleed).
- **Gates & Verification Added:** In-compiler `@[secret]`/`@*` + IR taint gate, standalone `lean-bincheck` Tier 1 fast PR gate (DOIT/DIT allowlist + branch/address/spill/wipe audit with deliberate mutation negative controls, zero per-app Valgrind or `dudect` required), Tier 2 release equivalence proofs, and `lean-bincheck`'s own 3-oracle CI (`Valgrind` + per-stepping `dudect` + stack/heap sentinel canary probe).
- **Key Takeaways:** The planned split has apps run an all-path static binary check (`lean-bincheck` with DOIT/DIT allowlists) across both x86-64 ELF and ARM64 Mach-O instead of duplicating Valgrind or timing rigs per repo; keep Valgrind, per-stepping `dudect`, and stack/heap sentinel probes one level up as independent oracles testing the checker itself (today Valgrind catches cases `lean-bincheck` misses), and document hardware-only residuals explicitly.

---

## Part V — Making CI Actually Good

### Chapter 16: Truthful CI: Negative Controls and Tamper-Evident Evidence
- **Core Idea:** CI fails silently when workflows run stale commits, release builds silently honor debug flags, or skipped jobs report green. Make CI incapable of lying: `test-mode-check` proves Release ignores `E2E` flags while Debug obeys them; `export-evidence` hashes every screenshot, log, and tested commit SHA from `run.json` and marks mismatched logs `contradictory`; reusable workflows are pinned by SHA and checked against manifests.
- **What We Build / Prove in Vouch:** Wire `test-mode-check`, `export-evidence --require-passed`, `journey-qa` negative controls, and workflow-SHA checks into Vouch's CI.
- **Gates & Verification Added:** Automated release-mode isolation check and cryptographic/hashed evidence manifests.
- **Key Takeaways:** Every gate needs a negative control, and every artifact needs provenance linking it back to the exact commit that ran.

### Chapter 17: Fast, Cheap, Honest Pipelines
- **Core Idea:** Slow or flaky CI trains engineers (and agents) to bypass it. Keep CI fast and readable without cutting corners: one sequential job that checks out once, builds Lean once, builds the Debug simulator app once and reuses it, and runs the few long journeys unsharded, instead of fanning `lean` / `app` / `media` / `release` jobs and journey shards across runners that each rebuild and contend for simulators; restore caches everywhere but never save them from a pull request; avoid booting an iOS simulator during CPU-heavy `xcodebuild` (532s vs 150s); print 30-second heartbeats so logs never look hung; and ship PR builds onto TestFlight on a `0.0.<PR>` preview train below release versions. The evidence: Winnow's move to one job and five journeys ([winnow-lean #177](https://github.com/winnowwallet/winnow-lean/pull/177)) cut its Simulator journeys from 24 min 07 s of CI wall time over 3 shards to 11 min 06 s on one runner.
- **What We Build / Prove in Vouch:** Vouch's one-job `ci.yml` on a hosted `macos-26` runner (`LeanNative`'s reusable `ios-app.yml`: one clean tree, Lean build, gates and book checks, Debug simulator build, Simulator journey with strict `journey-qa` and the `SPEC.md` diff, Release simulator and unsigned device builds, evidence upload), measured step by step, then grown with `test-mode-check` in the same job, and the PR preview pattern. Keeping coverage instrumentation out of CI eliminates double builds, a second instrumented cache, and Release cleanliness scans.
- **Gates & Verification Added:** LeanNative pin check between the manifest and the workflow, Lean build cache that pull requests restore and never save, evidence uploaded on failure too, heartbeat wrapper, and PR-vs-fork security split.
- **Key Takeaways:** Pipeline performance is a correctness feature: fast, reliable CI keeps the whole team inside the verification loops.

### Chapter 18: Running Real Hardware and Enclaves in CI
- **Core Idea:** When your product touches iOS simulators, real nodes, or Nitro enclaves, hosted runners eventually hit limits. Run self-hosted macOS KVM runners and QEMU-emulated Nitro enclaves (`vhost-vsock`) safely: isolate untrusted fork PRs back to hosted runners, prevent VM disk bloat and Linux compaction stalls, run pre-flight resource diagnostics, and print full failure reasons when an emulated enclave goes silent.
- **What We Build / Prove in Vouch:** Add QEMU enclave emulation (`--enclave`) and pre-flight host diagnostics to Vouch's CI recipe, drawing lessons from `macos-ci-runners` and `silo`.
- **Gates & Verification Added:** Pre-flight host/vsock checks and enclave smoke tests on every push.
- **Key Takeaways:** Self-hosted CI works when VMs are treated as reproducible artifacts, not pets.

### Chapter 19: Directing AI Agents Inside a Verified Harness
- **Core Idea:** Close the loop on Part I: show how an agent behaves inside Vouch's harness—which shortcuts `#assert_all_axioms`, `scripts/check-core`, `vouch-fuzz` differential fuzzing, and `journey-qa` catch, which shortcuts those gates missed, and why keeping coverage and CRAP out of CI avoids handing agents a gameable metric—and list what humans still own (threat models, adversarial assumptions, real-world postmortems, and deciding which invariants matter).
- **What We Build / Prove in Vouch:** Walk through concrete failure modes caught by the Vouch harness and summarize the complete verification architecture.
- **Gates & Verification Added:** End-to-end harness audit (`Appendix B` checklist).
- **Key Takeaways:** Cheap code generation doesn't remove the need for engineering judgment; it raises the ceiling of what judgment can enforce.

---

## Appendices

- **Appendix A: Just Enough Lean 4 in 15 Minutes** — Inductive types, structures, pattern matching, `Prop` vs `Bool`, `omega`/`simp`/`cases`/`induction`, and reading theorem signatures without getting lost in mathlib.
- **Appendix B: The Verification Checklist: Day 1 to Release** — Concrete day-1, pre-merge, and pre-release gates for apps, unikernels, cryptography, and CI, including a two-level secret-handling decision matrix separating what **applications** run (`@[secret]`/`@*` + standalone `lean-bincheck` Tier 1 fast PR gate with Intel DOIT / ARMv8.4 DIT allowlists, `%rsp` spill and DSE wipe checks, and Tier 2 opt-in release kernel equivalence proofs — zero per-app Valgrind or `dudect` required) from the **3-oracle meta-verification suite** (`Valgrind` mutation corpus, per-CPU-stepping `dudect`, and runtime stack/heap sentinel probes) that hardens `lean-bincheck` itself, alongside the explicit hardware-only residual (`DOITM`/`PSTATE.DIT` drop, GoFetch/DMP, Hertzbleed).
