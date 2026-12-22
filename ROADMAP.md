# Roadmap: Manuscript & Companion Stack

*Growing Verified Systems, Guided by Proofs* is developed alongside a compiling, proof-gated companion codebase (**Vouch**, in `code/vouch/`) and the open-source Lean 4 systems tooling underneath it. Every drafted chapter is anchored byte-for-byte to compiling code (`node scripts/build.mjs --check`) and verified in CI before publication.

---

## Manuscript Status (19 Chapters + 2 Appendices)

Every chapter below maps directly to the full blueprint in [OUTLINE.md](OUTLINE.md) and to concrete companion milestones in `code/vouch/`.

| Ch. / App. | Title | Status | Companion Code & Verification Milestones |
|---|---|---|---|
| **Part I** | **The New Economics of Correctness** | | |
| [Ch. 1](chapters/01-when-code-became-free.md) | When Code Became Free | **Drafted & Snippet-Verified** | `VouchCore` rolling-window `Policy.lean`, `approvals_safe` over observable outputs, `#assert_all_axioms` (`Vouch/Gate.lean`), `negative/check.sh`, and `scripts/test-build.mjs` |
| Ch. 2 | The Three Loops: Journeys, Invariants, and Gates | Planned | Map the three verification loops across the five compiled seams (`VouchCore`, `VouchCosigner`, `VouchApp`, `VouchOracle`, `VouchJourneys`) and CI targets |
| Ch. 3 | Shrink the Trusted Computing Base First | Planned | Walk through `scripts/check-core` import-closure enforcement, `check-no-swift`, and `check-frameworks` capability boundaries |
| **Part II** | **Growing the iOS App End to End (`Vouch` on LeanNative)** | | |
| [Ch. 4](chapters/04-the-walking-skeleton.md) | The Walking Skeleton | **Drafted & Snippet-Verified** | Day-one vertical slice across all five seams: LEB128 `VouchCore/Wire.lean` + `WireProofs.lean`, 50-line `vouch-cosigner` TCP process, zero-Swift `VouchApp` + `VouchApp/Spec.lean` (`cosigner_cmd_requires_biometric`), and `VouchOracle` + `vouch-fuzz` |
| Ch. 5 | One Model, Native Glass: The LeanNative App | Planned | Expand `VouchApp` screens (policy editor, signing review, history, refusal diagnostics) behind VoiceOver visible-English labels, `auth` + `keychain` manifest, and `check-frameworks` |
| Ch. 6 | Proving What Must Never Break | Planned | Deep dive into `LeanNative.Spec` / `CmdSpec` (`Html.advertises_iff`, `Spec.reachable_inv`, `CmdSpec.trace_origin`), `VouchApp/Gate.lean`, and closing proof escape hatches |
| [Ch. 7](chapters/07-typed-journeys-and-journey-qa.md) | English Journeys and Journey QA | **Drafted & Snippet-Verified** | One long Visible-English journey (`VouchJourneys/Main.lean`, seven steps) run on the iOS Simulator only, against one shared `vouch-cosigner`; `code/vouch/SPEC.md`, diffed against the `SPEC.md` the passing Simulator run writes; Simulator checkpoint PNGs; strict `journey-qa --backend heuristic --require-png`: each quoted string, number and approval/refusal word in a checkpoint's claim must be in the text macOS Vision OCR reads in that checkpoint's PNG, and a claim it cannot check fails the run ([leannative #116](https://github.com/LeanNative/leannative/pull/116)); and [LeanCov](https://github.com/leanplusplus/leancov) (now bundled as a local human/CLI tool in [`lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck)) branch coverage of `Vouch`, `VouchCore` and `VouchApp` from `vouch-test`, `vouch-fuzz` and the Simulator journey in one report (one measured run: 209 of 288 branches, 72.6%; 127 from the two suites alone). The false checkpoint claims reported in [leannative #113](https://github.com/LeanNative/leannative/issues/113) are now rejected, though a value paired with the wrong label still passes while it is on the screen; images are judged beyond OCR only with an external model backend |
| Ch. 8 | Pretty Tests, Coverage, and CRAP | Planned | [LeanCov](https://github.com/leanplusplus/leancov) (now bundled as a local human/CLI tool in [`lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck), outside CI) measures source-level branch coverage and reports McCabe and Cognitive CRAP per function. Planned: local thresholds on branch coverage and on the branches a change touches, CRAP gates, the co-signer process measured in the journey, and AST-guided mutation testing on `VouchCore` and `VouchApp` |
| Ch. 9 | Independent Oracles and Fuzzing | Planned | Today `VouchOracle` copies parts of the core's logic and `vouch-fuzz` runs one fixed seed, the same 21,418 steps each run ([#6](https://github.com/posix4e/growing-verified-systems/issues/6)). Extend `VouchOracle` + `vouch-fuzz` with coverage-guided fuzzing, delta-debugging minimization, commit-SHA-seeded CI runs, and persistent corpus regression replay |
| **Part III** | **Shrinking the Server into a Unikernel (`Vouch` on `silo-os`)** | | |
| Ch. 10 | Deleting the Operating System | Planned | Lift `VouchCore.Wire.handleBytes` untouched onto a bare-metal [`silo-os`](https://github.com/posix4e/silo-os) unikernel (`build-bare`), deleting Linux, libc, and POSIX sockets beneath `vouch-cosigner` |
| Ch. 11 | Drivers Against a Lying Machine | Planned | Add adversarial lying-device virtio-mmio/vsock tests, bounded-connection proofs, `Mini/` allocator/number proofs + `fuzz-alloc` interpreter-vs-C differential fuzzer, and QEMU `check-protection` |
| Ch. 12 | Remote Attestation and Measuring What Ships | Planned | Build reproducible `.bzImage` / `.eif` / TDX images with PCR measurements, answer `attest(nonce)` via `/dev/nsm`, and verify certificate chain, nonce, PCRs, and key binding offline inside `VouchApp` |
| Ch. 13 | Beyond Enclaves: Bare-Metal Devices and Physical Proof | Planned | Case studies across bare-metal phone signers and multi-cloud [`Proof of Geography`](https://github.com/jperla/proof-of-geography) TDX/Nitro anchors, plus `THREAT_MODEL.md` and `RISK.md` boundary audits |
| **Part IV** | **Formal Methods Against Side Channels** | | |
| Ch. 14 | Upgrading to Ed25519: Clean Spec vs. Constant-Time Code | Planned | Replace Vouch's unkeyed display-hash stub ([#7](https://github.com/posix4e/growing-verified-systems/issues/7)) with a separately written Ed25519 `Spec` and branchless machine-word `Ct`, prove `Ct = Spec` functional equivalence, wire `verify` into `VouchApp`, and delete the unproved fast path |
| Ch. 15 | Four Approaches Against Timing Leaks and Secret Residue | **Parked in [PR #2](https://github.com/posix4e/growing-verified-systems/pull/2) (reconciling Tool-vs-Oracle split)** | Reconcile PR #2 (`chapters/15-five-layers-against-secret-leaks.md` + 307-theorem `VouchSecrecy`) around the planned two-level architecture: apps are to run `@[secret]`/`@*` + in-tree [`lean-bincheck`](https://github.com/leanplusplus/lean4) (Tier 1 fast PR gate with Intel DOIT / ARMv8.4 DIT opcode allowlists, `%rsp` spill & `-O3` DSE wipe checks, no per-app Valgrind/`dudect`; Tier 2 opt-in release kernel equivalence proofs), while a `Valgrind` mutation corpus, per-CPU-stepping `dudect`, and runtime stack/heap sentinel probes are to serve as oracles testing `lean-bincheck` itself. Today `lean-bincheck` is an early, unproved linter over `objdump -d` text; none of this runs in this repository's CI (see horizon 4) |
| **Part V** | **Making CI Actually Good** | | |
| Ch. 16 | Truthful CI: Negative Controls and Tamper-Evident Evidence | Planned | Add `test-mode-check` (Release ignores `E2E`, Debug obeys), SHA-256 `export-evidence --require-passed` provenance manifests, and commit-SHA-pinned reusable workflows |
| Ch. 17 | Fast, Cheap, Honest Pipelines | Planned | Explain the one sequential CI job this repository runs today (`LeanNative`'s reusable `ios-app.yml` on a hosted `macos-26` runner: one checkout, one Lean build, one instrumented copy, one Debug simulator build that the journey runs on, Release simulator and unsigned device builds from the uninstrumented tree, Lean and instrumented caches saved only by runs that are not pull requests) and the evidence for it: [winnow-lean #177](https://github.com/winnowwallet/winnow-lean/pull/177) went from 14 Simulator journeys over 3 shards (24 min 07 s of CI wall time) to 5 unsharded (11 min 06 s), with one shared regtest `bitcoind`, and [winnow-lean #178](https://github.com/winnowwallet/winnow-lean/pull/178) then removed the headless journey mode and measured coverage in the same job (79.8% of branches with the Simulator journeys, 77.2% without). Planned: `test-mode-check` in the same job, `journey-media` video, and a `0.0.<PR>` TestFlight preview train |
| Ch. 18 | Running Real Hardware and Enclaves in CI | Planned | Self-hosted macOS KVM runners and QEMU-emulated Nitro enclaves (`--enclave` over `vhost-vsock`) with strict fork-PR isolation onto hosted runners and pre-flight host diagnostics |
| Ch. 19 | Directing AI Agents Inside a Verified Harness | Planned | End-to-end postmortem walkthrough of real shortcuts caught by `#assert_all_axioms`, `scripts/check-core`, `vouch-fuzz`, and `journey-qa`, and of shortcuts those gates missed ([#3](https://github.com/posix4e/growing-verified-systems/issues/3), [#5](https://github.com/posix4e/growing-verified-systems/issues/5), [#6](https://github.com/posix4e/growing-verified-systems/issues/6)); Cognitive CRAP is planned |
| **Appendices** | | | |
| App. A | Just Enough Lean 4 in 15 Minutes | Planned | Compact reader's guide to inductive types, structures, `Prop` vs. `Bool`, `omega`/`simp`/`cases`/`induction`, and reading theorem signatures without mathlib |
| App. B | The Verification Checklist: Day 1 to Release | Planned | Day-1, pre-merge, and pre-release checklists for apps, unikernels, cryptography, and CI, plus the two-level secret-handling decision matrix (App Gate: `@[secret]`/`@*` + in-tree [`lean-bincheck`](https://github.com/leanplusplus/lean4) with DOIT/DIT allowlists vs. Tool CI: 3-oracle `Valgrind` + per-stepping `dudect` + stack/heap sentinel probes + hardware-only residuals) |

---

## Companion Tooling Horizons

The manuscript tracks active work across the Lean 4 companion stack. Each horizon below links to live branches, open PRs, and published interactive artifacts.

### 1. `LeanNative` Visible-English Journeys, Strict `journey-qa` & LeanCov on the Simulator ([#112](https://github.com/LeanNative/leannative/pull/112), [#116](https://github.com/LeanNative/leannative/pull/116), [#119](https://github.com/LeanNative/leannative/pull/119), [#120](https://github.com/LeanNative/leannative/pull/120), [#121](https://github.com/LeanNative/leannative/pull/121), [#122](https://github.com/LeanNative/leannative/pull/122), [#123](https://github.com/LeanNative/leannative/pull/123), [#125](https://github.com/LeanNative/leannative/pull/125))

- Merged into `LeanNative` main, which `code/vouch` and `ci.yml` pin at `81d874ff`: VoiceOver visible-English selectors (`Find.{field, toggle, picker, labeled}`), the hybrid inline English + Visible-English `do`-DSL (`LeanNative.Journey.English`), a `SPEC.md` living specification written by every passing Simulator run (#122), `themedCheckpoint` (#123), `journey-qa`, and the reusable one-job `ios-app.yml` (#121) with LeanCov (#122, #125): the unit suites and the Debug simulator app are built from an instrumented copy, and every profile is merged into one report. Vouch's journey no longer has a headless mode. Since #116, the default heuristic backend checks each claim against its own evidence only (for a checkpoint, the text macOS Vision OCR reads in its PNG; for a step, its recorded actions) and fails the run on a claim it cannot check unless `--allow-unjudged` is passed, which this repository's CI never does. The four false claims reported in [#113](https://github.com/LeanNative/leannative/issues/113) are rejected; #113 is still open for its remaining items: binding each claim's values to the labels it pairs them with (today a value moved to the wrong label passes as long as it is on the screen, e.g. `'Approved spends' stays '102'` when `102` is on the screen as the last block, or the window and lifetime spends swapped), negative controls that swap or flip claims at run time against the active backend, and the default Anthropic model id. Since #125 it also reads each OCR line with its number-like words turned to digits, so a `0` that Vision reads as `O` no longer fails a true claim. It still judges no image beyond OCR text: clipped or overlapping UI needs an external model backend. Its negative control runs three sabotaged variants on every run: a counterfactual claim, a hollow step, and a fluent false claim with nothing checkable in it.
- Documentation: [`docs/JOURNEYS.md`](https://github.com/LeanNative/leannative/blob/main/docs/JOURNEYS.md).
- Planned next milestones: pixel-level visual negative controls in `journey-qa`, calling in-tree [`lean-bincheck`](https://github.com/leanplusplus/lean4) via `.secret.json` in post-link verification (2-tier iOS ARM64 Mach-O & enclave x86-64 ELF gate with Intel DOIT / ARMv8.4 DIT opcode allowlists and spill/wipe checks, no per-app Valgrind/`dudect` boilerplate), and a native Mac Catalyst developer workbench unifying `leancov` and binary-secrecy inspection. No compiler emits `.secret.json` yet.

### 2. Compile-Time Uniqueness (`@*`), `@[secret]` Zeroization, & Lean FRO 2027 Alignment ([`lean-unique` Roadmap](https://leanplusplus.github.io/lean-unique/roadmap.html))

- Tracks the [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4) compiler (`@[secret]` + `@*` compile-time uniqueness + `@&` borrows + DSE-resistant `lean_wipe_free_ctor` and register scrubbing, documented at [`secret.html`](https://leanplusplus.github.io/lean-unique/secret.html)). The uniqueness checker rejects sharing a secret; in the cases tested, drops of a whole owned secret emit `lean_wipe_free_ctor`; known gaps are tracked in lean-unique #1 and #2.
- Aligns directly with the [Lean FRO Year 4 – Part 1 Roadmap](https://lean-lang.org/fro/roadmap/y4-1/) (uniqueness annotations and stack-allocated objects slated for implementation in early 2027), showing why deterministic in-place secret zeroization gives uniqueness and stack allocation a security capability that CPU branch prediction cannot substitute for.

### 3. Interactive Binary-Secrecy + `leancov` Workbench Preview ([`lean-unique` Inspector](https://leanplusplus.github.io/lean-unique/inspector.html))

- Self-contained interactive preview uniting Lean 4 source (`@[secret]`/`@*` annotations and `leancov` branch/CRAP badges), `stage0`-vs-`stage1` emitted C diffs, and a steppable lifted x86-64 `Lprog` instruction scrubber with live register taint (`Pub`/`Sec`/`ObjPtr`/`Cleared`), `%rsp` stack-frame + heap-payload heatmaps, and a live **Intel DOIT / ARMv8.4 DIT Opcode Allowlist** indicator pill (`DOIT-safe` vs. flagged non-DOIT opcodes such as `div`, `lock`, and `xmm`).
- Illustrates the planned `LeanNative.Spec` truthfulness invariant, under which a green workbench badge would require a clean binary secrecy check, passing DOIT/DIT allowlist checks, tripped negative controls, oracle timing runs, full branch coverage, and zero surviving mutants. No such theorem exists yet. The preview separates the app gate from the planned 3-oracle suite (`Valgrind`, per-stepping `dudect`, and stack/heap sentinel probes) meant to test `lean-bincheck` itself.

### 4. In-tree [`lean-bincheck`](https://github.com/leanplusplus/lean4) (Planned 2-Tier App Gate + 3-Oracle CI) & `SecpCt` Hardening ([`winnow-lean#157`](https://github.com/winnowwallet/winnow-lean/issues/157))

- Today in-tree `lean-bincheck` lives in [`leanplusplus/lean4`](https://github.com/leanplusplus/lean4) (the standalone `leanplusplus/lean-bincheck` repository is archived, preserving `LeanBinCheckX86Ref`). It is an early, unproved linter over `objdump -d` text, reading a hand-written `.secret.json` manifest. It is not a lift into Lean and has no decoder. It reports CLEAN on four functions that branch on a secret (lean-bincheck #1), and its non-interference theorem is against a model defined from the checker's own abstract state (lean-bincheck #2). Nothing in this repository's CI runs it.
- Design, partly implemented: **Tier 1** a fast PR gate over x86-64 ELF and ARM64 Mach-O binaries enforcing Intel DOIT / ARMv8.4 DIT opcode allowlists, secret branch/address freedom, `%rsp`/`sp` stack-spill checks, `-O3` DSE-resistant wipe stores, and `-DNDEBUG` hygiene, so that apps need no per-app Valgrind or `dudect`; **Tier 2** opt-in/release Lean kernel binary equivalence proofs.
- The design moves `Valgrind` (`ctgrind` mutation corpus), per-CPU-stepping `dudect`, and runtime stack/heap sentinel canary probes one level up into `lean-bincheck`'s own CI as oracles testing the linter. Today ARM64 Mach-O is untested in that CI and the `dudect` oracle is not run in it; Valgrind catches cases `lean-bincheck` misses. Hardware residuals (`DOITM`/`PSTATE.DIT` drop, GoFetch/DMP, Hertzbleed) are outside any of these checks.
- Is meant to build on closing x86-64 stack-spill residue, mask value barriers, and explicit secret zeroization across `SecpCt` on the [`asm-lift-secpct` `LeanAsm`](https://github.com/winnowwallet/winnow-lean/tree/asm-lift-secpct/LeanAsm) study (`PAPER.md`, `SECRET_RFC.md`, `BLOG.md`), backed by the `0xF0` `lock`-prefix lifter extension in [`posix4e/machine-checked`](https://github.com/posix4e/machine-checked/tree/x86-lock-prefix), and feeds directly into Part IV (Chapters 14–15) and PR #2.

---

## What CI Runs Today, and What Is Planned

`.github/workflows/ci.yml` runs one sequential job on GitHub's hosted `macos-26` runner, on every pull request and push to `main`. The job is `LeanNative`'s reusable `ios-app.yml`, called at the commit `code/vouch` pins. In order:

- a check that `code/vouch/lake-manifest.json` pins the `LeanNative` commit `ci.yml` names;
- `lake build` of `code/vouch` (kernel-checking the theorems and running the `#assert_all_axioms` gates), with `code/vouch/.lake` restored from a cache that only runs that are not pull requests save; elan installs the pinned Lean toolchain on every run;
- seven tests on that uninstrumented build, started together, any failure failing the job. `scripts/check-no-sorry` on the build's log: it must say the build completed and hold no `sorry` warning;
- `scripts/check-pin`: `lakefile.toml`, `lake-manifest.json` (`rev` and `inputRev`) and both pins in `ci.yml` are one full commit;
- `negative/check.sh`;
- `scripts/check-core`;
- `vouch-test`;
- `vouch-fuzz` (fixed default seed);
- `node scripts/test-build.mjs`, `node scripts/build.mjs --check`, and the web-book build;
- (removed from CI; now a local human/CLI tool in [`leanplusplus/lean-sourcecheck`](https://github.com/leanplusplus/lean-sourcecheck)) previously, LeanCov v0.6.0 ran in CI on an instrumented copy of `code/vouch`;
- the Debug iOS Simulator build (`build-ios Debug iossim`) from that copy, and `check-no-swift`;
- `ui-tests`: the journey on a throwaway iPhone 17 Pro simulator (the runner image's newest iOS runtime with that model), driving that app against one `vouch-cosigner` built from the uninstrumented tree; the app must have written a coverage profile;
- strict `journey-qa --backend heuristic --require-png` over the run's checkpoint PNGs (macOS Vision OCR; no `--allow-unjudged`; its three negative controls must fail);
- `diff -u` of `code/vouch/SPEC.md` against the `SPEC.md` that run wrote;
- `leancov report`: the three profiles merged into one report, written to the job summary and, on a pull request, with the coverage of the branches it changes against the base branch. It sets no threshold, so it fails nothing;
- the Release iOS Simulator build (`build-ios Release iossim`) from the uninstrumented tree, `check-no-swift`, and `leancov check-clean`: the app must hold none of LeanCov's symbols or strings;
- the unsigned Release device build (`build-ios Release ios`) from the uninstrumented tree, checked the same two ways;
- an upload of the evidence (`journeys.json`, `SPEC.md`, PNGs, the recording, `journey-qa-report.json`, the coverage report as JSON, LCOV, HTML and Markdown, logs) as a workflow artifact, whether the job passed or not.

There is no headless journey run. What it covered is covered by the Simulator run of the same steps, and what no Simulator run can reach (a cancelled Face ID, malformed bytes on the wire) is in `vouch-test`, `vouch-fuzz` and the proofs, as it was.

`.github/workflows/pages.yml` deploys the web-book only after that job succeeds on `main`.

Planned, and not in the repository or its CI today: `lean-bincheck`, coverage thresholds and McCabe and Cognitive CRAP gates (LeanCov reports both and enforces neither), AST mutation testing, coverage-guided fuzzing, commit-seeded fuzz runs, `journey-media` video, and `test-mode-check`.

## Known Gaps in the Companion Code

- [#3](https://github.com/posix4e/growing-verified-systems/issues/3): any client can reset the co-signer's spending caps with `configure`.
- [#4](https://github.com/posix4e/growing-verified-systems/issues/4): `cosigner_cmd_requires_biometric` and `reachable_spends_safe` prove less than the chapter and README text said; the latter is about the app's own bookkeeping.
- [#5](https://github.com/posix4e/growing-verified-systems/issues/5): the axiom gate and `scripts/check-core` can be evaded.
- [#6](https://github.com/posix4e/growing-verified-systems/issues/6): `VouchOracle` copies the core's logic, and the fuzzer runs a fixed seed, the same 21,418 steps each run.
- [#7](https://github.com/posix4e/growing-verified-systems/issues/7): the approval tag is an unkeyed display hash, not an HMAC.
- [#8](https://github.com/posix4e/growing-verified-systems/issues/8): roadmap, README, and outline text that described planned tooling as existing; the Pages deploy did not wait for CI.
- `VOUCH_SIM_E2E_AUTH=1`, which the Simulator journey sets so the app answers Face ID itself, is honored by any build of `VouchApp`, Release included; nothing yet checks that a Release build ignores it (`test-mode-check`, Chapter 16).
- The LeanCov report undercounts the journey: the `vouch-cosigner` process it talks to is built from the uninstrumented tree, so `handleBytes` and the co-signer's decoders and encoders are counted only from `vouch-fuzz`. The app the journey drives is the instrumented Debug build; the uninstrumented app is built for iOS as Release and checked for Swift and for LeanCov, and CI never launches it.

---

## Sequencing From Here

1. **Finish Part II (`Vouch` on `LeanNative`)** — Draft Chapters 5, 6, 8, and 9 alongside the planned coverage and CRAP thresholds on the LeanCov report CI already prints, mutation testing, and corpus-backed `vouch-fuzz` (none of those gates exist in the repository yet), then fill in Part I framing chapters (Chapters 2–3).
2. **Lift `VouchCore.Wire.handleBytes` onto `silo-os` (Part III, Chapters 10–13)** — Port the 50-line co-signer transport onto bare metal, add lying-device driver suites, and verify Nitro/TDX remote attestation inside `VouchApp`.
3. **Upgrade Cryptography & Land Chapter 15 (Part IV, Chapters 14–15)** — Swap the unkeyed display-hash stub for proved `Ct = Spec` Ed25519 and merge the reconciled PR #2 Chapter 15 around `@[secret]`/`@*` + standalone `lean-bincheck` (2-tier DOIT/DIT app gate + 3-oracle tool self-verification) once `winnow-lean#157` and `stage1` `@[secret]` stabilize.
4. **Harden CI & Close the Loop (Part V, Chapters 16–19 & Appendices A–B)** — Ship `test-mode-check`, SHA-256 `export-evidence`, QEMU `--enclave` pipelines, and the complete Day-1 to Release checklist.
