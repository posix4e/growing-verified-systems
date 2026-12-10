# Chapter 7: English Journeys and Journey QA

Every team that tries to practice *Growing Object-Oriented Software, Guided by Tests* on a real native application eventually runs into a wall at the outer acceptance loop.

In GOOS, Freeman and Pryce insisted—rightly—that end-to-end acceptance tests must speak the language of the problem domain rather than the mechanics of widgets and sockets. When you read an Auction Sniper acceptance test, you read `auction.startSellingItem()`, `application.startBiddingIn(auction)`, and `application.showsSniperHasLostAuction()`. You did not read thirty lines of Swing button coordinates and `Thread.sleep(500)` calls.

Over the past fifteen years, though, teams building mobile and desktop apps were mostly stuck choosing between two broken interpretations of that advice.

The first dead end was **Cucumber and Gherkin**. On paper, writing `.feature` files in `Given / When / Then` English sounded just like GOOS. In practice, Gherkin severed the specification from the compiler. Every sentence in a `.feature` file matched its implementation through a hidden swamp of regular expressions (`@When("Alice sends (\\d+) units to (.+)")`). Non-engineers almost never wrote or maintained the `.feature` files; renaming a domain concept silently broke regex matching at runtime instead of failing compilation; step parameters threw away static types; and engineers spent half their week maintaining string-parsing glue on top of string-parsing glue.

Burned by regex theater, most serious engineering teams swung to the opposite extreme: **raw imperative driver scripts** in XCUITest, Espresso, Appium, or Playwright. They dropped the English layer altogether and wrote `tap "btn_approve_tx"`, `type "fld_amt" "60"`, and `waitUntil 5 "lbl_win" do return (← text "lbl_win") == "60 / 250"`, backed by a dedicated `Ids.lean` or `AccessibilityIdentifiers.swift` file holding eighty synthetic camelCase string constants.

When humans wrote all the code, raw driver scripts were merely unpleasant to read. When coding agents write UI code and UI tests at high speed, raw driver scripts fail in three structural ways:

1. **The `Ids.lean` tax hides broken screens.** Synthetic identifiers like `"addNote"` or `"approveBtn"` are invisible hooks, not what a person sees on glass. An agent can attach `"approveBtn"` to a button whose visible label says `"Cancel"`, or leave a text field with zero visible label so a human user has no idea which box takes the amount and which takes the block height, and the driver script passes without blinking.
2. **Polling noise drowns out the domain rule.** Every asynchronous host call or network round-trip forces the test author to write manual `waitUntil` closures, custom timeout strings, and `try ... catch` wrappers just to format what the screen actually showed when an assertion timed out. Half the file becomes plumbing.
3. **Accessibility trees are blind to pixels.** Neither a headless view-tree walk nor an XCUITest hierarchy query looks at the rendered glass. Two labels painted directly on top of each other, a refusal banner clipped off the bottom of an iPhone screen, dark text rendered over a dark card, or a truncated `"250..."` budget readout will pass every string-equality assertion in XCUITest while shipping an embarrassing or dangerous UI bug.

In `LeanNative`, we fix all three problems together—not by bringing back external `.feature` files, and not by piling more string IDs onto every widget, but by connecting **VoiceOver accessibility**, **Lean 4's extensible `do`-syntax**, **living `--spec` output**, and **multimodal `journey-qa` with a mandatory negative control** into a single compiled pipeline.

---

## Teach the UIKit Shell VoiceOver First—Delete `Ids.lean`

Ask yourself why most iOS test suites need an `Ids.lean` or `AccessibilityIdentifiers.swift` catalog in the first place. Usually, it is because a custom wrapper around `UITextField`, `UISwitch`, or a two-label summary row forgot to wire up Apple's accessibility labels—so XCUITest cannot find the control the way a person finds it.

Think about what happens if you solve that problem in the renderer instead of working around it in every app. **If a screen is genuinely usable by a blind person running iOS VoiceOver, every interactive control and every key-value readout on that screen already has a clear, visible English name.**

Because every `LeanNative` app shares one generated Objective-C UIKit shell (`LeanNativeShell/Render.lean`) alongside one shared XCUITest harness (`framework/native/testkit/LNDriver.m`) and one headless wire runner (`LeanNative/Journey/Wire.lean`), teaching the shell VoiceOver once fixes every app at once:

- Every `.input` field sets `control.accessibilityLabel` directly from its visible English label (falling back to its placeholder when no label is shown), so `Find.field "Vault name"` or `Find.field "Amount"` finds the exact `UITextField` on Simulator glass and the exact `.input` node in `--wire` mode.
- Every `.button`, `.toggle` (`UISwitch`), and `.picker` menu exposes its visible English label (`"Create vault"`, `"Approve with Face ID"`).
- Every key-value summary row (`.labeled "Window spend" "60 of 250"`) exposes both its English row label and its current value so `Find.labeled "Window spend"` reads `"60 of 250"` identically in `--wire` and through `LNDriver.m` on a booted iPhone Simulator.
- Explicit `.id` and `Find.inside` remain available purely for disambiguating genuinely repeated rows (such as multiple items in a history list), never as mandatory boilerplate on ordinary forms and buttons.

Look at the incentive alignment that creates. You no longer maintain a shadow dictionary of camelCase widget IDs (`vaultNameInputId`, `maxPerRequestFieldId`, `windowSpendValueId`). Even better, testability and accessibility become the exact same discipline: if you cannot write `enter "60" into "Amount"` or `see "Window spend" is "60 of 250"` in a journey, your screen was missing a label that a real user—sighted or using VoiceOver—needed anyway.

---

## Hybrid Inline English + Visible-English DSL in Lean 4

Once controls answer to their visible English labels, how should a journey itself be written?

If you write *only* low-level clicks and field entries, a reader (and an automated QA reviewer) can see twenty individual taps without knowing what business promise those twenty taps were supposed to establish. On the other hand, if you try to hide the clicks behind pure prose macros or regexes, you re-create Cucumber: one ambiguous verb and nobody knows what code actually ran.

Lean 4 lets us put **both layers inline in the same type-checked `.lean` file** using scoped `do`-notation macros (`LeanNative.Journey.English`):

1. **Top-level journey title and story paragraph** (`journey "Title" """Plain-English story...""" where`), stating the user's goal and the domain guarantee in sentences a product owner, security auditor, or new teammate can read cold.
2. **Named English step claims** (`step "English claim of what happens and what the user sees" do ...`), breaking the journey into logical scenes. Each `step` measures its wall-clock window (`startMs` to `endMs` relative to journey start, matching timestamps inside the Simulator video recording), logs `✓ <claim>` as it finishes, prefixes any inner failure with the step claim that broke, and records every DSL action and visual checkpoint executed inside it.
3. **Scoped Visible-English DSL sentences** inside each `step` block—real, compiled Lean expressions with zero regexes and zero manual polling loops:
   - `launch` and `launchEnv` start the app (either as an in-process/child `--wire` worker or on the booted iOS Simulator).
   - `enter "100" into "Max per spend"` and `click "Create vault"` (or `tapButton`) automatically scroll off-screen form rows into the viewport before acting, eliminating "element not hittable below the fold" flakes on smaller iPhone screens.
   - `turnOn` / `turnOff` inspect a toggle's current boolean state before tapping so setting a switch is idempotent, and `choose ... from ...` drives native menus identically across `--wire` and UIKit.
   - `see "Window spend" is "60 of 250"`, `seeText "Refused"`, and `seeNo "Create vault"` auto-poll across asynchronous socket and biometric turns (`20ms` retry cadence in `--wire`, `250ms` in XCUITest) and produce plain-English actual-versus-expected diagnostics if the deadline expires—deleting manual `waitUntil` closures and `try ... catch` error formatters completely.
   - `checkpoint "01-vault-ready" "Treasury vault is active with 0 of 250 window spend and 0 of 500 lifetime spend"` captures a screenshot (`screenshots/01-vault-ready.png` on Simulator, `screenshots/01-vault-ready.wire.json` view snapshot in `--wire`) paired with an explicit visual claim for Journey QA.

Because `when` or `step` or `enter` are declared as `scoped syntax` inside `LeanNative.Journey.English`, existing `LeanNative.Journey` callers keep full backward compatibility without identifier collisions, while any journey file that opens `LeanNative.Journey.English` reads top-to-bottom like an executable GOOS specification.

---

## Growing Vouch Through Four End-to-End Journeys

In `code/vouch/VouchJourneys/Main.lean`, four hybrid English journeys exercise Vouch from the outside in against a real spawned `vouch-cosigner` TCP process. Together, they demonstrate our verification split from Chapter 1: universal state bounds belong in `VouchCore/Proofs.lean` and `VouchApp/Spec.lean`, while concrete user workflows, clear error diagnostics, multi-step window recovery, and honest fault recovery live in journeys.

We already met Journey 1 (`walkingSkeleton`) in Chapter 4 when we stood up Vouch's walking skeleton—creating `"Alice Treasury"`, verifying Keychain storage and co-signer connectivity, and co-signing `60` sats to `"bc1q-bob"` behind Face ID. Running that exact journey against the real UIKit shell on a booted iPhone Simulator captures the `02-first-spend-approved` glass screenshot below:

![Real iOS Simulator checkpoint `02-first-spend-approved` from Journey 1: Alice Treasury after co-signing 60 sats to `bc1q-bob` at block 100 with MAC tag `mac-09e305b8` and `Approved spends` 1](../media/02-first-spend-approved.png)

Now look at how cleanly Journeys 2, 3, and 4 read in that exact same DSL.

### Journey 2: Rolling-Window Burst Protection, Expiry, and the Lifetime Ceiling

Our second journey demonstrates by concrete, visible example what `approvals_safe` proved universally: two `100`-sat spends at blocks `10` and `12` fill `200 of 250` in the `10`-block window and block a `60`-sat burst at block `19`; advancing to block `20` expires the block-`10` spend (`10 + 10 ≤ 20`) while keeping block `12` live so a `90`-sat spend succeeds (`190 of 250` window, `290 of 350` lifetime); and even after another full window expires at block `40`, a `70`-sat spend is stopped cold by the non-resetting `350`-sat lifetime ceiling:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#rolling_window_journey -->
```lean
def rollingWindowAndLifetime : Journey :=
  journey "Rolling window blocks a burst, then frees budget as blocks advance while lifetime cap holds"
    "Spends inside the 10-block window accumulate against the 250-sat window cap; advancing past 10 blocks expires old window spends without ever resetting the 350-sat lifetime ceiling."
  where
    step "Alice opens a vault with a 250-sat 10-block window and a 350-sat lifetime cap" do
      launchWithFreshCosigner
      enter "Rolling Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "350" into "Lifetime cap"
      click "Create vault"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 350"

    step "Two 100-sat spends at blocks 10 and 12 fill 200 of 250 in the rolling window" do
      enter "bc1q-ops-1" into "Recipient"
      enter "100" into "Amount"
      enter "10" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "100 of 250"
      enter "bc1q-ops-2" into "Recipient"
      enter "100" into "Amount"
      enter "12" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "200 of 250"
      see "Lifetime spend" is "200 of 350"

    step "A 60-sat spend at block 19 breaches the 250-sat window cap and is refused" do
      enter "bc1q-burst" into "Recipient"
      enter "60" into "Amount"
      enter "19" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds rolling window cap"
      see "Window spend" is "200 of 250"
      see "Lifetime spend" is "200 of 350"
      see "Approved spends" is "2"
      checkpoint "03-window-burst-refused"
        "Rolling Vault shows Refused: exceeds rolling window cap with Window spend 200 of 250"

    step "At block 20 the block-10 spend expires, freeing budget for a 90-sat spend" do
      enter "bc1q-rollover" into "Recipient"
      enter "90" into "Amount"
      enter "20" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Approved 90 sats to bc1q-rollover"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "290 of 350"
      see "Approved spends" is "3"
      checkpoint "04-window-rollover-approved"
        "Rolling Vault shows Approved 90 sats to bc1q-rollover with Window spend 190 of 250 and Lifetime spend 290 of 350"

    step "Even after another window expires at block 40, a 70-sat spend is refused by the 350-sat lifetime cap" do
      enter "bc1q-drain" into "Recipient"
      enter "70" into "Amount"
      enter "40" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds lifetime vault cap"
      see "Lifetime spend" is "290 of 350"
      see "Approved spends" is "3"
      checkpoint "05-lifetime-cap-refused"
        "Rolling Vault shows Refused: exceeds lifetime vault cap with Lifetime spend 290 of 350"
```

Notice what isn't in that listing: zero `Thread.sleep` calls, zero `waitUntil` polling lambdas, zero camelCase widget IDs, and zero mocked server responses. Every `click "Approve with Face ID"` crosses the real Face ID capability and the real TCP socket to `vouch-cosigner`, and every `see "Window spend" is ...` polls the rendered `.labeled` row until the asynchronous reply settles on screen. Here is the real Simulator screenshot captured at checkpoint `03-window-burst-refused`:

![Real iOS Simulator checkpoint `03-window-burst-refused` from Journey 2: Rolling Vault at block 12 with 2 approved spends refusing the 60-sat burst at block 19 as `Refused: exceeds rolling window cap`](../media/03-window-burst-refused.png)

### Journey 3: Policy Bouncer Refusals Leave the Ledger Untouched

Our third journey exercises the remaining policy boundaries end to end—anchoring `"Bouncer Vault"` with a `40`-sat spend at block `50`, then firing a zero-amount request (`0`), a backward block height (`49 < 50`), and an oversize single spend (`101 > 100`), verifying that every refusal renders its exact English diagnosis while `Window spend`, `Lifetime spend`, and `Approved spends` never budge:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#policy_bouncer_journey -->
```lean
def policyBouncerRefusals : Journey :=
  journey "Policy bouncer refuses zero amounts, backward blocks, and per-spend breaches without moving the ledger"
    "After one valid spend anchors the ledger at block 50, the co-signer rejects zero-value, non-monotone block, and over-limit single spends while keeping totals unchanged."
  where
    step "Alice creates a vault and records a 40-sat spend at block 50" do
      launchWithFreshCosigner
      enter "Bouncer Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      enter "bc1q-seed" into "Recipient"
      enter "40" into "Amount"
      enter "50" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "40 of 250"
      see "Last block" is "50"
      see "Approved spends" is "1"

    step "A zero-amount spend is refused without changing the ledger" do
      enter "bc1q-zero" into "Recipient"
      enter "0" into "Amount"
      enter "50" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: spend amount must be greater than zero"
      see "Lifetime spend" is "40 of 500"
      see "Approved spends" is "1"

    step "A spend claiming block 49 below last block 50 is refused" do
      enter "bc1q-rewind" into "Recipient"
      enter "20" into "Amount"
      enter "49" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: block height moved backward"
      see "Last block" is "50"
      see "Lifetime spend" is "40 of 500"

    step "A 101-sat spend above the 100-sat per-spend cap is refused" do
      enter "bc1q-oversize" into "Recipient"
      enter "101" into "Amount"
      enter "51" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds max per spend"
      see "Window spend" is "40 of 250"
      see "Lifetime spend" is "40 of 500"
      see "Approved spends" is "1"
      checkpoint "06-policy-bouncer-refusals"
        "Bouncer Vault shows Refused: exceeds max per spend with Lifetime spend 40 of 500 and Approved spends 1"
```

### Journey 4: Faults Fail Closed (`failNext` and Killing the Co-Signer)

Happy-path and policy-refusal journeys assume the phone's hardware and the network behave cleanly. In production, users cancel Face ID prompts with a thumb slip, cellular connections drop inside elevators, and remote servers restart mid-request.

Our fourth journey injects both faults deliberately and verifies that Vouch fails closed without recording a phantom spend or wedging the UI:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#fault_journey -->
```lean
def faultsFailClosed : Journey :=
  journey "Faults fail closed: cancelled Face ID and an offline co-signer never approve a spend"
    "Device authentication failure and co-signer loss both fail closed: neither fault advances the ledger or records an approval."
  where
    step "Alice creates a vault while the co-signer is online" do
      launchWithFreshCosigner
      enter "Fail-Closed Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      see "Co-signer" is "Connected"
      see "Approved spends" is "0"

    if ← headless then
      step "Cancelling Face ID blocks the spend locally before contacting the co-signer" do
        failNext "auth"
        enter "bc1q-unauthed" into "Recipient"
        enter "50" into "Amount"
        enter "10" into "Block height"
        click "Approve with Face ID"
        see "Status" is "Face ID cancelled"
        see "Co-signer" is "Connected"
        see "Window spend" is "0 of 250"
        see "Approved spends" is "0"

    step "Stopping the co-signer process makes the next spend fail closed as unreachable" do
      stopActiveCosigner
      enter "bc1q-offline" into "Recipient"
      enter "50" into "Amount"
      enter "10" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Co-signer unreachable"
      see "Co-signer" is "Unreachable"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 500"
      see "Approved spends" is "0"
      checkpoint "07-offline-cosigner-fails-closed"
        "Fail-Closed Vault shows Co-signer unreachable and Unreachable with Window spend 0 of 250 and Approved spends 0"
```

Look closely at two techniques in `faultsFailClosed`:

1. **Gated host-capability fault injection (`if ← headless then` + `failNext "auth"`).** In `--wire` mode (`headless == true`), the journey harness owns the simulated capability shell, so `failNext "auth"` instructs the shell to reject the very next biometric prompt as cancelled. Vouch transitions back to `.idle`, shows `"Face ID cancelled"`, keeps `Co-signer` `"Connected"` without sending a single packet over TCP (confirming operationally what `cosigner_cmd_requires_biometric` proved across all traces!), and keeps `Approved spends` at `"0"`. Gating that step with `if ← headless` lets the exact same `faultsFailClosed` definition run cleanly on a real iOS Simulator too!
2. **Real process termination (`stopActiveCosigner`).** In the final step—running identically in `--wire` mode *and* on a booted iOS Simulator—`stopActiveCosigner` kills the real `vouch-cosigner` child process mid-session before Alice taps `"Approve with Face ID"`. Face ID succeeds on device, the TCP connection to `127.0.0.1` fails, `VouchApp.perform` posts `Host.cosignerOffline`, and the screen honestly reports `"Co-signer unreachable"` with `Window spend` still `"0 of 250"` and `Approved spends` still `"0"`.

Every journey in `allJourneys` is wrapped in `withManagedCosigner` (plus a top-level `try ... finally VouchJourneys.cleanupActiveCosigner` in `main`), guaranteeing that each journey starts against a clean `vouch-cosigner` instance on an ephemeral localhost port and that zero stray server processes survive even if an assertion fails partway through. On the iOS Simulator, checkpoint `07-offline-cosigner-fails-closed` records the exact fail-closed screen after `stopActiveCosigner` terminates the co-signer:

![Real iOS Simulator checkpoint `07-offline-cosigner-fails-closed` from Journey 4: Fail-Closed Vault after `stopActiveCosigner` kills `vouch-cosigner`, showing `Co-signer` `Unreachable`, `Status` `Co-signer unreachable`, and `Approved spends` 0](../media/07-offline-cosigner-fails-closed.png)

---

## One Journey File, Four Engineering Artifacts

In a traditional mobile org, four separate teams maintain four separate representations of what the app does—and all four drift apart before the first release ships:

- Product maintains a Markdown or Notion spec describing user flows;
- Mobile engineers maintain fast unit/view-model mocks for PR checks;
- QA engineers maintain slow XCUITest or Appium scripts for nightly Simulator runs;
- Marketing manually takes screenshots on somebody's laptop whenever the website looks too stale to bear.

With `LeanNative.Journey.English`, a single compiled journey list in `VouchJourneys/Main.lean` drives all four outputs from one source of truth:

| Mode / Tool | How It Runs | Speed | Artifact Produced | What It Catches |
|---|---|---|---|---|
| **Headless Wire (`LEANNATIVE_DRIVER=wire`)** | Runs `VouchApp` directly as a child process answering from its pure `Html` tree against real `vouch-cosigner` TCP | Under 2 seconds | `journeys.json`, `coverage.json`, `screenshots/*.wire.json` | Broken state transitions, missing visible labels, wire/server regressions, unhandled `Msg`/`Cmd` variants, fault-injection failures |
| **Living Specification (`--spec`)** | Executes every journey headless and formats verified titles, stories, `✓` step claims, and visual checkpoints | Under 2 seconds | `code/vouch/SPEC.md` (diff-checked in CI) | Stale documentation; missing or unreadable behavioral guarantees |
| **Simulator Glass (`ui-tests` + `export-evidence` + `journey-media`)** | Drives the compiled Objective-C UIKit `.app` on a booted iPhone Simulator via `LNDriver.m` | 1–2 minutes (shardable across runners) | SHA-256-attributed `screenshots/*.png`, `videos/journey.mp4`, `evidence.json`, `journey-provenance.json` | Real UIKit layout, VoiceOver label wiring in `Render.lean`, scrolling, keyboard focus, Catalyst/iOS shell bugs; builds product website media |
| **Multimodal Audit (`framework/native/ci/journey-qa`)** | Default backend: compares English claims with recorded DSL action text and snapshot text by string and keyword rules, checks PNG/MP4 headers, and runs a text-level negative control; images are judged only when an external model backend is configured | Seconds per run | Pass/fail QA audit report | No-op steps and claims whose quoted text or numbers are absent from the recorded text; clipped or overlapping UI and visual-vs-claim mismatches only with an external model backend |

Look first at `--spec`. Running `vouch-journeys --spec /tmp/vouch-wire --spec-out SPEC.md` executes all four journeys against the real `vouch-cosigner` binary, records `17/17` `Msg` variants and `3/3` `Cmd` variants in `coverage.json`, and writes `code/vouch/SPEC.md` verbatim:

```markdown
# Living Specification

## 1. Walking skeleton: Alice creates a vault and co-signs her first spend

Alice configures a 2-of-2 vault with rolling-window and lifetime limits, authenticates with Face ID, and receives a MAC-tagged co-signature from the live co-signer.

### Steps

- ✓ Alice creates a vault with per-spend, rolling-window, and lifetime caps
- ✓ Alice approves 60 sats to bc1q-bob at block 100 behind Face ID

### Visual Checkpoints

- `01-vault-ready` — Alice Treasury shows Window spend 0 of 250, Lifetime spend 0 of 500, and Connected co-signer
- `02-first-spend-approved` — Alice Treasury shows Approved 60 sats to bc1q-bob with Window spend 60 of 250 and Lifetime spend 60 of 500
```

Because CI runs `vouch-journeys --spec` into a scratch path and `diff -u`s the generated file against `code/vouch/SPEC.md`, the specification in the repository can never drift out of sync with what the system actually executes.

Now look closely at the third row (`export-evidence` and `journey-media`). In `LeanNative`, Simulator screenshots and screen recordings are not disposable CI attachments you squint at only after a failure. `export-evidence` verifies that both `xcresulttool` and `xcodebuild.log` ended in `** TEST SUCCEEDED **` (marking any disagreement `"contradictory"`), checks that every PNG on disk matches a real XCTest attachment byte-for-byte with SHA-256 hashes, rejects truncated recordings (under half the test duration), and pins `run.json`'s `source.revision` rather than trusting `HEAD` of whatever checkout ran the post-processor. From there, `journey-media` transcodes `videos/journey.mp4` (`H.264`, up to `720p` at `12 fps`) and emits `journey-provenance.json` so your public documentation and product walkthroughs rebuild straight from CI on every merge.

---

## Multimodal Journey QA—and the Negative Control That Keeps the Judge Honest

Let's talk plainly about "AI visual QA," because ninety percent of what people demo on social media under that label is verification theater.

If you take five screenshots from a test run, hand them to a vision-capable model with a prompt like *"Review these screenshots and tell me if the UI looks good,"* the model will reply *"Everything looks clean and properly aligned! PASS"* almost every single time. Models trained to be helpful assistants are sycophantic by default. Left without structural anchors and negative controls, an LLM judge in CI will happily rubber-stamp a screen showing `"Window spend: 0 of 250"` right after a step that claimed `"Window spend advances to 60 of 250"`, or bless a journey where a coding agent wrote a glowing four-sentence `step` description wrapping an empty `pure ()` block.

`framework/native/ci/journey-qa` turns Journey QA from an impressionistic vibe check into a falsifiable engineering gate through two mechanisms: **three-way cross-examination** and a **mandatory sabotaged negative control**.

### 1. Three-Way Cross-Examination (`English ↔ DSL Trace ↔ Glass`)

Because our hybrid journeys record structured metadata on every `step` (`title`, `startMs`, `endMs`, `passed`, `actions`, `checkpoints`) alongside `coverage.json` and visual snapshots, `journey-qa` never asks an open-ended question. For every journey in `journeys.json`, it checks three layers against each other:

```text
  [1] English Promise            journey title, story, step claims, checkpoint claims
          │
          ▼  (Must execute real actions & assertions matching the claim)
  [2] Recorded Execution Trace   recorded DSL actions, startMs..endMs, coverage.json,
          │                      and .wire.json visible view-tree snapshots
          ▼  (Must match rendered pixels & visible values on screen)
  [3] Rendered Glass Media       screenshots/<name>.png + videos/journey.mp4 slice
```

First, deterministic structural checks run before any model is consulted:

- Every journey and every `step` must have `passed == true`, non-decreasing timestamps (`startMs ≤ endMs`), and non-empty recorded DSL actions or assertions—catching hollow `step "..." do pure ()` placeholders immediately.
- Every `checkpoint` must have a non-empty artifact on disk (a valid PNG header with non-zero dimensions on Simulator runs, or a valid `.wire.json` view snapshot in `--wire` runs), and on Simulator runs the recording `videos/journey.mp4` must exist and cover the journey timeline.
- Concrete quoted values, numbers, and domain status phrases asserted in a `checkpoint` claim or `step` claim must align with the visible text present on screen (extracted deterministically from the `.wire.json` visible tree in headless runs, plus OCR text of `screenshots/<name>.png` on macOS Simulator runs; video frames are not inspected).

Second, when a multimodal backend is configured (`--backend auto` picking up an environment model key when `JOURNEY_QA_ENABLE_API=1`, or a custom `JOURNEY_QA_CMD`), the vision model receives checkpoint PNGs paired with their *exact* checkpoint claims, step claims, and recorded DSL actions—instructed to fail on any clipped text, overlapping controls, unreadable contrast, obscured buttons, or contradiction between the claim and the rendered pixels. Without one—the default, and what this book's CI runs—only the deterministic text checks above run: no image is judged, and a checkpoint claim rewritten to be false passes as long as it contains no quoted text or number missing from the recorded text ([leannative #113](https://github.com/LeanNative/leannative/issues/113)).

### 2. The Mandatory Sabotaged Negative Control

Now ask the question from Chapter 1 that separates real gates from theater: **how do we know `journey-qa` can actually fail today?**

Maybe an API wrapper silently swallowed an error and defaulted to `"pass"`. Maybe a prompt tweak made the vision model overly forgiving. Maybe the heuristic text matcher normalized away numbers by mistake. If `journey-qa` only ever runs on passing commits, a broken judge looks identical to a healthy app.

So on **every single invocation** (on by default, disabled only during internal self-recursion), after `journey-qa` verifies your real evidence bundle, it automatically constructs two **sabotaged evidence bundles** against your real screenshots and snapshots—one replacing the first checkpoint claim with a fixed sentence quoting text and numbers that appear nowhere in the evidence, one emptying the first step's recorded actions—and runs the same deterministic checks on each (and the external backend, when one is active, on the first):

1. If the real bundle **fails**, `journey-qa` fails and reports the defect in your app or journey.
2. If the real bundle **passes**, `journey-qa` immediately runs the sabotaged bundle.
3. If the judge **accepts the sabotaged bundle**, `journey-qa` exits non-zero (`negative control failed: checker accepted a sabotaged claim!`) and fails CI!

Be exact about what that buys you. On every run, the auditor has to reject one claim quoting text and numbers absent from *that commit's own evidence*, and one hollow step, before its `"PASS"` counts. The control sabotages claim text and an action list, never a screenshot, so it does not show that the auditor would catch a plausible false claim or a visual defect.

---

## Where Journeys Stop and Proofs Take Over

It is worth pausing at the end of Chapter 7 to appreciate how cleanly English Journeys and formal proofs divide the work—and how much simpler each side becomes when you stop forcing one tool to do the other's job.

When teams have *only* end-to-end UI tests, they try to brute-force state-space confidence through slow three-minute Simulator scripts, leading to brittle two-hour CI queues that still miss subtle rolling-window boundary sequences. Conversely, when formal-methods projects have *only* proofs, they prove a gorgeous theorem over an abstract transition function while shipping a broken button label, an unhooked Face ID callback in Objective-C, or an unreadable error banner on an iPhone screen.

In Vouch, each loop carries the exact burden it is best suited for:

- **English Journeys, `SPEC.md`, and `journey-qa`** verify *connection, legibility, and glass*: that a real person (or VoiceOver user) can drive the visible English controls of `VouchApp`, cross a real TCP socket to `vouch-cosigner`, recover cleanly when Face ID cancels or the server drops offline, produce living `SPEC.md` documentation that never drifts from the code, and render on Simulator glass (the pixels are judged only when `journey-qa` has an external model backend configured).
- **Formal Invariants (`VouchCore/Proofs.lean`, `WireProofs.lean`, `VouchApp/Spec.lean`) and Differential Fuzzing (`vouch-fuzz`)** verify *universality*: that across every sequence of a million spend requests, every LEB128 boundary, and every interleaved host message, no unauthenticated command ever leaves the phone and no approved spend sequence ever violates `Safe`.

In Chapter 8, we drop one level inward from journeys to examine how source-level branch coverage (`leancov`), Cognitive CRAP, and AST-guided mutation testing keep complex untested branches out of our Lean modules as Vouch grows.
