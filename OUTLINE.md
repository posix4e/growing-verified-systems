# Book Outline: *Growing Verified Systems, Guided by Proofs*

**Subtitle:** *Journeys, Invariants, Unikernels, and Truthful CI in the Age of AI*
**Worked-Example System:** **Vouch** — a policy-enforced co-signing vault that starts as a LeanNative iOS app talking to a hosted policy server, then shrinks that server into a `silo-os` unikernel with constant-time signing proved equal to its specification, compiler-checked `@[secret]` and `@*` unique-ownership contracts, post-link binary lifting and stack-residue checks, Valgrind and silicon timing gates with negative controls, remote attestation, and truthful CI.

---

## Part I — The New Economics of Correctness

### Chapter 1: When Code Became Free
- **Core Idea:** Freeman & Pryce's *GOOS* assumed typing code was expensive and trusted mocked unit tests to guard against human typos. AI coding agents inverted those economics: code is nearly free, while specification fidelity, attack surface, and verification honesty are scarce. Practices that used to look like NASA cosplay—formal proofs, visual QA on every commit, independent zero-shared-code oracles, continuous fuzzing, and bare-metal unikernels—are now practical for a single engineer.
- **What We Build / Prove in Vouch:** Introduce Vouch (`VouchCore` spending-limit state machine, `Ledger.inv`, `run_preserves_inv`, `#assert_axioms` gate, and the first pretty-spec rules).
- **Gates & Verification Added:** Axiom gate forbidding `sorryAx` and extra axioms; `SPEC.md` generated from test execution; snippet drift check in CI.
- **Key Takeaways:** When agents write the implementation, your job is designing the invariant, shrinking the trusted computing base (TCB), and ensuring no test or CI check can lie.

### Chapter 2: The Three Loops: Journeys, Invariants, and Gates
- **Core Idea:** Replace GOOS's classic double loop (acceptance + mocked unit tests) with three nested verification loops:
  1. **Outer Loop:** End-to-end **Journeys** against real systems + multimodal **Journey QA**.
  2. **Middle Loop:** **Formal Invariants, Proof Gates, and Architecture Seams** checked on every compile.
  3. **Inner Loop:** **Zero-Shared-Code Differential Fuzzing**, coverage-guided fuzzing, and **Source-Level Coverage + Cognitive CRAP**.
- **What We Build / Prove in Vouch:** Map Vouch's three loops onto concrete targets (`vouch-test`, `Vouch.Gate`, `journeys --wire`, simulator journeys, and `leancov`).
- **Gates & Verification Added:** Separate fast headless gates from full end-to-end fixture runs without weakening either.
- **Key Takeaways:** Never mock your own core; push nondeterminism to thin edges and verify the edges against real processes.

### Chapter 3: Shrink the Trusted Computing Base First
- **Core Idea:** The cheapest bug to fix and the easiest theorem to prove is the layer you deleted. AI makes building clean, minimal runtimes viable instead of importing megabytes of OS, framework, and wrapper glue.
- **What We Build / Prove in Vouch:** Define Vouch's two clean boundaries: the app boundary (`Model`, `Msg`, `update`, `view`, `cmds` rendered by a generated Objective-C shell with zero per-app Swift) and the server boundary (`ByteArray → ByteArray` ready to lift onto bare metal).
- **Gates & Verification Added:** Manifest capability checks (`check-no-swift`, `check-frameworks`) and core import-closure rules (`check-core`).
- **Key Takeaways:** A small TCB makes formal verification, side-channel auditing, and deterministic testing tractable.

---

## Part II — Growing the iOS App End to End (`Vouch` on LeanNative)

### Chapter 4: The Walking Skeleton
- **Core Idea:** Following GOOS, grow a minimal vertical slice end to end before adding features—proving the build, proofs, wire protocol, and CI pipeline on day one.
- **What We Build / Prove in Vouch:** Wire `VouchCore` into a minimal `LeanNative` app (`Init`, `Approve`, `Refuse`) plus a hosted HMAC-SHA256 co-signer stub speaking a length-prefixed protocol over localhost/stdin-stdout.
- **Gates & Verification Added:** Headless CLI `selftest`, protocol check, `#assert_all_axioms Vouch`, and day-1 CI workflow.
- **Key Takeaways:** A walking skeleton with real proof and protocol gates prevents architectural drift before the codebase grows.

### Chapter 5: One Model, Native Glass: The LeanNative App
- **Core Idea:** Build real UIKit / Mac Catalyst interfaces in pure Lean 4 via the Elm architecture (`Html Msg`, typed `Host` responses, and `perform` effects), using manifest-declared capabilities (Face ID / LocalAuthentication, Keychain, HTTPS).
- **What We Build / Prove in Vouch:** Complete Vouch's iOS screens: vault setup, policy limits editor, signing request review, approval history, and refusal diagnostics, backed by Keychain + Face ID.
- **Gates & Verification Added:** Shell grammar check, `check-no-swift`, `check-frameworks` asserting the built `.app` links only declared Apple frameworks.
- **Key Takeaways:** Typed views eliminate dead buttons and unhandled UI events by construction; declarative manifests keep platform surface area auditable.

### Chapter 6: Proving What Must Never Break
- **Core Idea:** State application-level invariants (`Spec` / `CmdSpec`) that link framework guarantees (`Html.advertises_iff`, `Session.reach_coherent`, `Session.step_origin`) to domain safety rules—and enforce module boundaries in tests so AI agents cannot bypass them.
- **What We Build / Prove in Vouch:** Prove that no UI interaction or host message can approve a spend violating `Ledger.inv`, bypass Face ID when required, or mutate limits silently; enforce import-closure boundaries (`check-core`) and legacy-adapter seams (inspired by MailVault's `seam.test.ts` and `tool-token-reach.test.ts`).
- **Gates & Verification Added:** Build-failing axiom gate (`Gate.lean`), `sorry`-warning grep in CI, and import-closure check script.
- **Key Takeaways:** Invariants guard *future edits* by humans and AI alike; boundary tests keep temporary adapters from leaking into the core.

### Chapter 7: Typed Journeys and Journey QA
- **Core Idea:** Write end-to-end user journeys in Lean using the exact control IDs referenced by `view` (`Html.identified`), execute them both headless (`--wire`) and on a real iOS Simulator (`LNDriver`), test deliberate failures (`Faults.lean`, `failNext`), and run **Journey QA**—where multimodal AI inspects every screenshot and video against the journey's claims on every commit and generates the product website directly from verified media.
- **What We Build / Prove in Vouch:** Implement Vouch's core journeys (`createVaultAndApprove`, `windowResetAndLifetimeCap`, `faceIdCancelled`, `cosignerNetworkFault`) producing `evidence.json`, screenshots, stitched walkthrough video, and generated product docs, plus a Journey QA check verifying visual state matches step assertions.
- **Gates & Verification Added:** Compile-time UI ID binding, headless + simulator journey parity, fault-injection coverage tracking, and Journey QA visual audit.
- **Key Takeaways:** What can be shown by example lives in journeys and generated documentation (letting you architect code from your docs), while what has to hold for every input is carried by formal proofs; visual Journey QA closes the gap between state assertions and what appears on glass.

### Chapter 8: Pretty Tests, Coverage, and CRAP
- **Core Idea:** Tests should read like a clear specification (`SPEC.md` generated directly from real, unmocked test runs), and coverage should measure *actual source-level branches*, not C-codegen noise—paired with McCabe CRAP, Cognitive CRAP, and AST-guided mutation testing to surface complex, under-tested code.
- **What We Build / Prove in Vouch:** Expand Vouch's `SPEC.md` test suite, run source-level instrumentation (`leancov`), inspect Cognitive CRAP hotspots, and run AST mutation testing to verify the suite catches subtle off-by-one and policy-bypass mutants.
- **Gates & Verification Added:** `SPEC.md` up-to-date check, `--changed` CRAP threshold gate, and mutation-score reporting.
- **Key Takeaways:** High Cognitive CRAP means "simplify the architecture," not "write filler unit tests."

### Chapter 9: Zero-Shared-Code Oracles and Fuzzing
- **Core Idea:** When AI makes writing code cheap, write *two* completely independent implementations—a dead-simple clean-room oracle and the production engine—sharing zero code, and hammer them together with coverage-guided and differential fuzzing.
- **What We Build / Prove in Vouch:** Build an independent clean-room reference policy & wire parser oracle in a second module (zero shared helpers with `VouchCore`), wire up deterministic SplitMix64 coverage-guided fuzzing (`LeanCov.Fuzz` style) with delta-debugging minimization, panic aborts, and commit-SHA-seeded CI runs.
- **Gates & Verification Added:** Differential fuzzer equivalence gate + fixed-iteration commit-seeded CI fuzz run + corpus regression replay.
- **Key Takeaways:** Differential fuzzing against an independent oracle catches whole classes of bugs—especially parser mismatches and edge-case state divergence—that self-authored unit tests miss.

---

## Part III — Shrinking the Server into a Unikernel (`Vouch` on `silo-os`)

### Chapter 10: Deleting the Operating System
- **Core Idea:** Replace Vouch's hosted policy server (OS, libc, runtime, HTTP stack, package dependencies) with a `silo-os` Lean unikernel: a pure `ByteArray → ByteArray` service where every host byte is parsed in Lean, and the minimal runtime replaces hand-written C with `Mini/`—a small typed language embedded as Lean data.
- **What We Build / Prove in Vouch:** Port Vouch's co-signer service unchanged onto `silo-os`, inspect the boot stub and minimal runtime boundary, enforce zero-copy buffer ownership and off-heap region lending at compile time with `@*` uniqueness (`uniqueness-v2`) and `@&` borrows, and measure the reduction in compiled image size and attack surface.
- **Gates & Verification Added:** Unikernel build check (`build-bare`), image-contents audit, and identical `sim-test` behavior across hosted and minimal runtimes.
- **Key Takeaways:** If your service is a pure function `ByteArray → ByteArray`, switching from a Linux container to a bare-metal enclave requires changing only the thin platform shell.

### Chapter 11: Drivers Against a Lying Machine
- **Core Idea:** Hardware and hypervisors can lie. Write virtio-mmio, vsock, and attestation drivers in Lean, test them in hosted memory against adversarial devices that corrupt rings, forge lengths, or stall, and differential-fuzz the `Mini/` runtime interpreter against its printed and compiled C.
- **What We Build / Prove in Vouch:** Add `DriverTest`-style adversarial host tests for Vouch's vsock framing and NSM requests, plus bounded-connection proofs and `Mini/` allocator/number proofs + differential fuzzer (`fuzz-alloc`).
- **Gates & Verification Added:** Lying-device driver suite, `Mini/` interpreter vs compiled C fuzzer, and QEMU boot + memory-protection tests (`check-protection`).
- **Key Takeaways:** Differential fuzzing `Mini/`'s formal interpreter against compiled C tests your C compiler against your Lean proofs on every input the fuzzer reaches. It is evidence about the compiler, not a proof.

### Chapter 12: Remote Attestation and Measuring What Ships
- **Core Idea:** An enclave is only trustworthy if the client verifies *what exact code* is running inside it. Build reproducible `.bzImage` / `.eif` / TDX images whose pinned dependencies and boot command line enter the cryptographic measurements (PCRs), guard against the subtle compiler pitfalls that shift binary hashes (cross-host `-O3 -fPIC` versus `-O2` codegen drift, `$HOME` paths embedded by non-`NDEBUG` header assertions, and missing `-DNDEBUG` flags doubling instruction counts and triggering machine outlining), and verify the attestation document inside Vouch's iOS app before trusting the co-signer.
- **What We Build / Prove in Vouch:** Have Vouch's unikernel answer `attest(nonce)` via the Nitro Secure Module (`/dev/nsm`), and have the LeanNative iOS client verify the certificate chain, nonce, PCRs, and public key binding offline.
- **Gates & Verification Added:** Reproducible measurement verification and end-to-end attestation journey against QEMU-emulated Nitro enclave.
- **Key Takeaways:** Pinning inputs in the build manifest turns a git commit into a cryptographic measurement a user's phone can verify.

### Chapter 13: Beyond Enclaves: Bare-Metal Devices and Physical Proof
- **Core Idea:** Once a system is a self-contained Lean unikernel with no Linux or libc, the exact same architecture reaches unexpected targets: a dedicated bare-metal phone signer (like `tricorder` on a Pixel 9 Pro XL with no Android) and multi-cloud Proof-of-Geography anchors (`pog-silo-anchor`, `pog-tdx-anchor`) that turn speed-of-light RTT and $O(K^3)$ Byzantine spherical geometry into unforgeable location proofs.
- **What We Build / Prove in Vouch:** Case-study walkthrough comparing Vouch's Nitro co-signer with a bare-metal override-key phone signer and PoG's TDX/Nitro anchor unikernels.
- **Gates & Verification Added:** Hardware-boundary threat modeling (`THREAT_MODEL.md`, `RISK.md`) mapping every promise to the specific proof, fuzzer, or hardware assumption behind it.
- **Key Takeaways:** Small surface area compounds: one Lean runtime and driver core can target cloud enclaves, consumer hardware, and multi-cloud verification anchors.

---

## Part IV — Formal Methods Against Side Channels

### Chapter 14: Upgrading to Ed25519: Clean Spec vs. Constant-Time Code
- **Core Idea:** Upgrade Vouch from HMAC-SHA256 to real asymmetric Ed25519 signing—without trusting an opaque C crypto library. Write two implementations sharing zero code: a readable mathematical specification (`Spec`) and a branchless constant-time implementation on machine words (`Ct`), differential-fuzz them, prove them functionally equal, and **delete the unproved fast path**.
- **What We Build / Prove in Vouch:** Implement Vouch's clean-room Ed25519 spec and constant-time Ed25519 signer, prove roundtrip/functional equivalence theorems, and wire `verify` into the iOS app.
- **Gates & Verification Added:** Spec-vs-CT differential fuzzer + equivalence proof gate + signature self-check before a signature leaves the signer.
- **Key Takeaways:** Proving constant-time code equal to a textbook spec gives you confidence in both correctness and simplicity without maintaining two production paths.

### Chapter 15: Five Layers Against Secret Leaks
- **Core Idea:** Side channels and secret memory residue survive clean mathematical abstractions and optimizing compilers alike. Proving that branchless Lean code equals its textbook specification closes the math gap and says nothing about what Lean's LCNF passes, reference-counted allocator, or Clang `-O3` emit onto silicon. Five layers each close a hazard the others cannot see:
  1. **Functional Equivalence (a proof of the math):** Prove CT matches Spec for every input—while showing directly (`naiveSame4_eq_ctEq4`) that short-circuiting equality satisfies the exact same functional specification yet compiles to secret-dependent branches.
  2. **Compiler-Enforced Secret and Unique-Ownership Contracts (`Mini/Constant.lean` + `@[secret]` built on `@*` uniqueness):** Check minimal-runtime primitives in `Mini/Constant.lean` and enforce `@[secret]` directly in the Lean compiler on curve and signing functions. Because reference-counted sharing (`m_rc > 1`) prevents deterministic zeroization and `isShared` cold allocator paths spill secret registers onto the stack, `@[secret]` requires `@*` unique ownership (`m_rc == 1`) plus `@&` borrows—rejecting secret branches, `Nat`, division, and secret indexing; eliding `isShared`; hoisting allocations ahead of secret loads; emitting DSE-resistant `lean_wipe_free_ctor`, `no-sse`/`+nosimd`, `zero_call_used_regs`, and stack scrubbing; and enabling hardware `DOITM` (`MSR_IA32_UARCH_MISC_CTL`) at boot.
  3. **Post-Link Binary Lifting and Residue Auditing (`Lean -> C -> Asm -> Lean`):** Because Lean stops at `.c`, a standalone post-build binary tool for `LeanNative` and `silo-os` reads `.secret.json`, lifts the actual linked x86-64 ELF or iOS ARM64 Mach-O bytes back into Lean (`machine-checked` / `code-verification`), proves binary functional equivalence, and runs a proved taint, `%rsp` stack-residue, and Dead-Store-Elimination wipe checker (`audit_clean_noninterference`).
  4. **Dynamic Binary and Silicon Timing Gates With Mandatory Negative Controls (`CtCheck` + `dudect`):** Run the minimal-runtime binary under Valgrind (`ct-check-min`) with keys and nonces marked undefined alongside an intentional `ct-check-min leak` that *must* fail with exit code 9, and run empirical Welch's t-tests (`dudect`) on target silicon across both random and rare carry-boundary classes (`2^-224` normalization edges).
  5. **Verified Developer Legibility (`LeanNative` Workbench):** Combine `leancov` branch coverage, Cognitive CRAP, and mutation survivors with lifted binary taint and stack-slot residue in one `LeanNative` developer GUI governed by a proved UI truthfulness theorem (`secret_badge_positive_iff`).
- **What We Build / Prove in Vouch:** Prove branchless word primitives (`VouchSecrecy.Ct`), prove non-interference and stack-residue soundness for the binary micro-op auditor plus three mandatory negative controls (`VouchSecrecy.Audit`), prove the developer workbench badge invariant (`VouchSecrecy.Workbench`), and wire `ct-check-min`, `secrecy-audit`, and `dudect` controls into the build.
- **Gates & Verification Added:** Compiler `@[secret]` / `@*` contract gate + post-link `secrecy-audit` binary taint/spill/wipe gate + Valgrind `ct-check-min` / `leak` gate + silicon boundary `dudect` check.
- **Key Takeaways:** Removing `isShared` barely moves array benchmarks when branch predictors guess `m_rc == 1`, yet it is essential for secrets; never trust a side-channel or zeroization check without a negative control that fails on purpose, and never confuse a source proof with what the C compiler emitted.

---

## Part V — Making CI Actually Good

### Chapter 16: Truthful CI: Negative Controls and Tamper-Evident Evidence
- **Core Idea:** CI fails silently when workflows run stale commits, release builds silently honor debug flags, or skipped jobs report green. Make CI incapable of lying: `test-mode-check` proves Release ignores `E2E` flags while Debug obeys them; `export-evidence` hashes every screenshot, log, and tested commit SHA from `run.json` and marks mismatched logs `contradictory`; reusable workflows are pinned by SHA and checked against manifests.
- **What We Build / Prove in Vouch:** Wire `test-mode-check`, `export-evidence --require-passed`, negative controls, and workflow-SHA checks into Vouch's CI.
- **Gates & Verification Added:** Automated release-mode isolation check and cryptographic/hashed evidence manifests.
- **Key Takeaways:** Every gate needs a negative control, and every artifact needs provenance linking it back to the exact commit that ran.

### Chapter 17: Fast, Cheap, Honest Pipelines
- **Core Idea:** Slow or flaky CI trains engineers (and agents) to bypass it. Keep CI fast and readable without cutting corners: separate clean jobs on main-only caches, avoid booting an iOS simulator during CPU-heavy `xcodebuild` (532s vs 150s), print 30-second heartbeats so logs never look hung, shard simulator journeys across runners and stitch them into one video, and ship PR builds onto TestFlight on a `0.0.<PR>` preview train below release versions.
- **What We Build / Prove in Vouch:** Configure Vouch's parallel `lean` / `app` / `release` / sharded-journey pipeline and PR preview pattern.
- **Gates & Verification Added:** Sharded evidence stitching, heartbeat wrapper, and PR-vs-fork security split.
- **Key Takeaways:** Pipeline performance is a correctness feature: fast, reliable CI keeps the whole team inside the verification loops.

### Chapter 18: Running Real Hardware and Enclaves in CI
- **Core Idea:** When your product touches iOS simulators, real nodes, or Nitro enclaves, hosted runners eventually hit limits. Run self-hosted macOS KVM runners and QEMU-emulated Nitro enclaves (`vhost-vsock`) safely: isolate untrusted fork PRs back to hosted runners, prevent VM disk bloat and Linux compaction stalls, run pre-flight resource diagnostics, and print full failure reasons when an emulated enclave goes silent.
- **What We Build / Prove in Vouch:** Add QEMU enclave emulation (`--enclave`) and pre-flight host diagnostics to Vouch's CI recipe, drawing lessons from `macos-ci-runners` and `silo`.
- **Gates & Verification Added:** Pre-flight host/vsock checks and enclave smoke tests on every push.
- **Key Takeaways:** Self-hosted CI works when VMs are treated as reproducible artifacts, not pets.

### Chapter 19: Directing AI Agents Inside a Verified Harness
- **Core Idea:** Close the loop on Part I: show how an agent behaves inside Vouch's harness—when `#assert_axioms`, `check-core`, Cognitive CRAP diffs, differential fuzzing, and Journey QA catch subtle agent shortcuts automatically—and list what humans still own (threat models, adversarial assumptions, real-world postmortems, and deciding which invariants matter).
- **What We Build / Prove in Vouch:** Walk through concrete failure modes caught by the Vouch harness and summarize the complete verification architecture.
- **Gates & Verification Added:** End-to-end harness audit (`Appendix B` checklist).
- **Key Takeaways:** AI doesn't remove the need for engineering judgment; it raises the ceiling of what judgment can enforce.

---

## Appendices

- **Appendix A: Just Enough Lean 4 in 15 Minutes** — Inductive types, structures, pattern matching, `Prop` vs `Bool`, `omega`/`simp`/`cases`/`induction`, and reading theorem signatures without getting lost in mathlib.
- **Appendix B: The Verification Checklist: Day 1 to Release** — Concrete day-1, pre-merge, and pre-release gates for apps, unikernels, cryptography, and CI.
