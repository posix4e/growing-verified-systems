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
   - `checkpoint "01-vault-ready" "'Alice Treasury' shows a 'Window spend' cap 'of 250' and a 'Lifetime spend' cap of '300'"` captures a screenshot (`screenshots/01-vault-ready.png` on Simulator, `screenshots/01-vault-ready.wire.json` view snapshot in `--wire`) paired with an explicit visual claim for Journey QA.

Because `when` or `step` or `enter` are declared as `scoped syntax` inside `LeanNative.Journey.English`, existing `LeanNative.Journey` callers keep full backward compatibility without identifier collisions, while any journey file that opens `LeanNative.Journey.English` reads top-to-bottom like an executable GOOS specification.

---

## Growing Vouch Through One Long Journey

In `code/vouch/VouchJourneys/Main.lean`, one hybrid English journey, `aliceVault`, exercises Vouch from the outside in against one real `vouch-cosigner` TCP process. It is seven steps long: Alice creates a vault, co-signs her first spend, hits the rolling-window cap, meets each of the co-signer's other refusals, watches the window free budget, runs into the lifetime cap, and loses the co-signer. The same definition runs headless against the app's own `update` and `view` and on a booted iPhone Simulator, with no `if ← headless` branch anywhere in it. Together with the proofs it demonstrates our verification split from Chapter 1: universal state bounds belong in `VouchCore/Proofs.lean` and `VouchApp/Spec.lean`, while one concrete user workflow, its error messages, its window recovery and its fault handling live in the journey.

### Why One Long Journey Instead of Many Short Ones

The first version of this chapter had four journeys: a walking skeleton, a rolling-window journey, a "policy bouncer", and a fault journey. Each launched the app, typed the same five vault limits, created a vault, and spawned its own `vouch-cosigner`. That is the shape most UI suites grow into, one journey per feature, and it has three costs that only show up later.

1. **Setup is paid per journey, and on glass it dominates.** Launching the app under XCTest, filling a form and waiting for the co-signer costs seconds on a simulator, against milliseconds headless. Four journeys paid it four times to reach the screen the previous journey had just left.
2. **Short journeys invite mode branches.** The old fault journey had a step wrapped in `if ← headless then` because `failNext "auth"` can make the shell's Face ID answer fail only in the headless driver. A journey that does something different on glass is two journeys sharing a name, and the Simulator run no longer shows what the headless run checked.
3. **Fixtures multiply.** One co-signer per journey (and, in a wallet, one regtest node per suite) is more processes to start, wait for, and reap, and more ways to leak one.

[Winnow](https://github.com/winnowwallet/winnow-lean), the Bitcoin wallet built on the same framework, measured what consolidating buys ([winnow-lean #177](https://github.com/winnowwallet/winnow-lean/pull/177)). It went from 28 headless journeys to 5 that run identically headless and on the Simulator, and moved the protocol-only coverage the dropped journeys had into its fast Lean unit and regtest suites. Its 28 headless journeys took 6 min 53 s; the 5 take about 1 min 10 s to 1 min 20 s. On the Simulator, 14 journeys split over 3 shards took 24 min 07 s of CI wall time; the 5, unsharded on one runner, take 11 min 06 s including the build, the boot, the recording, and OCR over 39 checkpoint PNGs. Its regtest suites and headless journeys now share one `bitcoind` instead of starting one each.

Vouch is smaller, but the same three rules apply:

- **One fixture for the whole run.** `VouchJourneys/Harness.lean` spawns `vouch-cosigner` the first time a journey calls `launchVouch` and keeps it until the run ends (`cleanupCosigner` in `main`'s `finally`). No other suite in Vouch talks to a live co-signer, so here "shared" means one process for every journey rather than one per journey.
- **Only what a person does on glass.** Cancelling Face ID cannot be forced on the Simulator, so it left the journey. It is covered where it can be covered on every input: `cosigner_cmd_requires_biometric` (Chapter 4) proves that a co-sign command is emitted only when `biometricSucceeded` answers the pending request, and `vouch-test` checks both halves of a cancel: that `VouchApp.perform` turns the shell's `{"ok":false}` answer to `auth` (a cancel or a failed match) into `biometricFailed`, by running it against effects that answer that way, and that `biometricFailed` returns the model to idle with `"Face ID cancelled"`, emits no command, and records no spend. What stays mode-specific is one launch variable, not a step: the iOS 27 simulator asks for a device passcode that no journey can type, so on the Simulator `launchVouch` sets `VOUCH_SIM_E2E_AUTH=1` and the app answers `auth` itself, while headless the wire shell answers it.
- **Fewer, longer, identical.** Four journeys with seven checkpoints became one journey with seven steps and seven checkpoints. Headless it runs in about 1.4 s, against about 2 s for the four. On the Simulator, on the same iPhone 17 Pro simulator and the same Mac, the four took 151 s of journey time (169 s for the whole `ui-tests` run); the one takes 92 s (101 s). Most of what remains is typing: its 32 `enter`s took 68 of those 92 s.

### The Walking Skeleton, Continued

We met the journey's first two steps in Chapter 4 when we stood up Vouch's walking skeleton: Alice creates `"Alice Treasury"` with a `100`-sat per-spend cap, `250` sats per `10`-block window and a `300`-sat lifetime cap, the co-signer reports `"Connected"`, the owner key is `"Stored in Keychain"`, and she co-signs `60` sats to `"bc1q-bob"` at block `100` behind Face ID. On a booted iPhone Simulator, checkpoint `02-first-spend-approved` captures this screen:

![Real iOS Simulator checkpoint `02-first-spend-approved`: Alice Treasury after co-signing 60 sats to `bc1q-bob` at block 100, with `Approved spends` 1 and a `Co-signed (mac-…)` tag](../media/02-first-spend-approved.png)

![The same checkpoint in dark mode, `02-first-spend-approved-dark`, taken by `themedCheckpoint` on the same run](../media/02-first-spend-approved-dark.png)

`themedCheckpoint` took the dark one: the same screen once more in the other appearance, on the run's own simulator: `ui-tests` passes its UDID as `LEANNATIVE_SIMULATOR_UDID`, so switching to dark mode never touches another simulator booted on the same Mac. Headless, it is an ordinary `checkpoint`.

The rest of the journey keeps going on the same vault, in the same DSL.

### Rolling-Window Burst Protection

The third step shows by example what `approvals_safe` proves universally. A `100`-sat spend at block `102` brings the window to `160 of 250`; another `100` sats at block `109` would make `260` inside the `10`-block window, and the co-signer refuses it:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#rolling_window_steps -->
```lean
    step "'100' to 'bc1q-ops' at block '102' fills '160 of 250', and '100' more at block '109' is 'Refused: exceeds rolling window cap'" do
      enter "bc1q-ops" into "Recipient"
      enter "100" into "Amount"
      enter "102" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      enter "bc1q-burst" into "Recipient"
      enter "100" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      see "Lifetime spend" is "160 of 300"
      see "Approved spends" is "2"
      see "Status" is "Refused: exceeds rolling window cap"
      checkpoint "03-window-burst-refused"
        "'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'rolling window cap'"
```

Notice what isn't in that listing: zero `Thread.sleep` calls, zero `waitUntil` polling lambdas, zero camelCase widget IDs, and zero mocked server responses. Every `click "Approve with Face ID"` crosses the Face ID capability and the real TCP socket to `vouch-cosigner`, and every `see "Window spend" is ...` polls the rendered `.labeled` row until the asynchronous reply settles on screen. The last `see` before a checkpoint also scrolls its row into view, which decides what the screenshot shows. Here is checkpoint `03-window-burst-refused` on the Simulator:

![Real iOS Simulator checkpoint `03-window-burst-refused`: Alice Treasury at last block 102 with 2 approved spends, refusing the 100-sat burst at block 109 as `Refused: exceeds rolling window cap`](../media/03-window-burst-refused.png)

### Policy Refusals Leave the Ledger Untouched

The fourth step fires the co-signer's remaining refusals at the same vault: a zero amount, a block height (`101`) below the last approved one (`102`), and a single spend (`101`) above the `100`-sat per-spend cap. Each renders its own English diagnosis, and the budget rows do not move:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#policy_bouncer_steps -->
```lean
    step "Amount '0', block '101' after '102', and '101' over the per-spend cap are each turned away, and 'Approved spends' stays '2'" do
      enter "bc1q-zero" into "Recipient"
      enter "0" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: spend amount must be greater than zero"
      enter "bc1q-rewind" into "Recipient"
      enter "20" into "Amount"
      enter "101" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: block height moved backward"
      enter "bc1q-oversize" into "Recipient"
      enter "101" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      see "Lifetime spend" is "160 of 300"
      see "Last block" is "102"
      see "Approved spends" is "2"
      see "Status" is "Refused: exceeds max per spend"
      checkpoint "04-policy-bouncer-refusals"
        "'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'max per spend'"
```

### Window Expiry and the Lifetime Ceiling

At block `110` the block-`100` spend has aged out of the window (`100 + 10 ≤ 110`) while the block-`102` spend is still in it, so a `90`-sat spend is approved and the window reads `190 of 250`. Twenty blocks later the window is empty, and a `60`-sat spend is still refused, because the lifetime ceiling never resets (`250 + 60 > 300`):

<!-- snippet: code/vouch/VouchJourneys/Main.lean#lifetime_steps -->
```lean
    step "At block '110' the first spend has left the window, so '90' to 'bc1q-rollover' makes '190 of 250'" do
      enter "bc1q-rollover" into "Recipient"
      enter "90" into "Amount"
      enter "110" into "Block height"
      click "Approve with Face ID"
      see "Approved spends" is "3"
      see "Lifetime spend" is "250 of 300"
      see "Window spend" is "190 of 250"
      showTop
      checkpoint "05-window-rollover-approved"
        "'Window spend' reads '190 of 250', 'Lifetime spend' reads '250 of 300' and 'Last block' reads '110'"

    step "At block '130' the window is empty, yet '60' to 'bc1q-drain' is 'Refused: exceeds lifetime vault cap'" do
      enter "bc1q-drain" into "Recipient"
      enter "60" into "Amount"
      enter "130" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "250 of 300"
      see "Last block" is "110"
      see "Approved spends" is "3"
      see "Status" is "Refused: exceeds lifetime vault cap"
      checkpoint "06-lifetime-cap-refused"
        "'Last block' stays '110' and 'Status' reads 'Refused: exceeds' 'lifetime vault cap'"
```

### The Co-Signer Goes Away

Users cancel Face ID prompts, phones lose their connection in elevators, and servers restart mid-request. The last step kills the real co-signer process and checks that Vouch fails closed:

<!-- snippet: code/vouch/VouchJourneys/Main.lean#fault_steps -->
```lean
    step "With the co-signer process stopped, '50' at block '131' fails closed as 'Co-signer unreachable'" do
      stopCosigner
      enter "bc1q-offline" into "Recipient"
      enter "50" into "Amount"
      enter "131" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "250 of 300"
      see "Last block" is "110"
      see "Approved spends" is "3"
      see "Co-signer" is "Unreachable"
      see "Status" is "Co-signer unreachable"
      themedCheckpoint "07-offline-cosigner-fails-closed"
        "'Last block' stays '110', 'Co-signer' reads 'Unreachable' and 'Status' reads 'Co-signer' 'unreachable'"
```

`stopCosigner` kills the run's `vouch-cosigner` before Alice taps `"Approve with Face ID"`. Face ID succeeds on the device, the TCP connection to `127.0.0.1` fails, `VouchApp.perform` posts `Host.cosignerOffline`, and the screen reports `"Co-signer unreachable"` with the ledger exactly where it was: `250 of 300` lifetime and `3` approved spends. Because this runs identically on the Simulator, the checkpoint is a real screenshot of the fail-closed screen:

![Real iOS Simulator checkpoint `07-offline-cosigner-fails-closed`: Alice Treasury after `stopCosigner` kills `vouch-cosigner`, showing `Approved spends` 3, `Co-signer` `Unreachable`, and `Status` `Co-signer unreachable`](../media/07-offline-cosigner-fails-closed.png)

### Claims Quote the Screen

Read the checkpoint claims again: `"'Last block' stays '110', 'Co-signer' reads 'Unreachable' and 'Status' reads 'Co-signer' 'unreachable'"`. Every value is in quotes, and every quoted value is something on that screen. That is not style. As the next sections show, `journey-qa` checks each quoted string and number against the claim's own evidence, the visible text of that checkpoint's snapshot headless and what macOS Vision reads in its PNG on the Simulator, and fails the run on a claim it cannot check. So a claim can name only what the screenshot shows, the way OCR reads it.

The first Simulator run of this journey failed `journey-qa` on six of its seven checkpoints, and every failure was a true finding about the claims. After a tap on `"Approve with Face ID"` the screen stays scrolled to the button, so the budget rows a claim named were above the fold; the status text wraps onto two lines in its narrow column, so OCR reads `"Refused: exceeds"` and `"rolling window cap"` as two strings; Vision read the `0` of `"0 of 300"` as the letter `O`, and missed a lone `3`. The fixes are in the listings above: claims quote the wrapped pieces as two quotations, avoid single digits, and the one checkpoint about the budget calls `showTop` first to scroll its rows into view. A headless-only suite would never have told us that four of these claims named text no one could see.

---

## One Journey File, Four Engineering Artifacts

In a traditional mobile org, four separate teams maintain four separate representations of what the app does—and all four drift apart before the first release ships:

- Product maintains a Markdown or Notion spec describing user flows;
- Mobile engineers maintain fast unit/view-model mocks for PR checks;
- QA engineers maintain slow XCUITest or Appium scripts for nightly Simulator runs;
- Marketing manually takes screenshots on somebody's laptop whenever the website looks too stale to bear.

With `LeanNative.Journey.English`, the one compiled journey in `VouchJourneys/Main.lean` drives all four outputs from one source of truth:

| Mode / Tool | How It Runs | Speed | Artifact Produced | What It Catches |
|---|---|---|---|---|
| **Headless Wire (`scripts/journeys --wire`)** | Runs `VouchApp` directly as a child process answering from its pure `Html` tree against the real `vouch-cosigner` over TCP | About 1.4 seconds | `journeys.json`, `coverage.json`, `screenshots/*.wire.json` | Broken state transitions, missing visible labels, wire/server regressions, unhandled `Msg`/`Cmd` variants |
| **Living Specification (`--spec`)** | Executes the journey headless and formats its verified title, story, `✓` step claims, and visual checkpoints | The same run | `code/vouch/SPEC.md` (diff-checked in CI) | Stale documentation; missing or unreadable behavioral guarantees |
| **Simulator Glass (`scripts/journeys`: `ui-tests`)** | Drives the compiled Objective-C UIKit `.app` on a throwaway iPhone Simulator via `LNDriver.m`, the same steps as headless | About 1.5 minutes for the journey, plus the app build | `screenshots/*.png` (light, plus dark for themed checkpoints), `journey.mp4`, `journeys.json`, `run.json`, `device.json` | Real UIKit layout, VoiceOver label wiring in `Render.lean`, scrolling, keyboard focus, what is actually on screen at each checkpoint |
| **Evidence Audit (`framework/native/ci/journey-qa --backend heuristic`)** | Checks structure and timing, then each claim's quoted strings, numbers and approval/refusal words against that claim's own evidence (snapshot text headless, Vision OCR of the PNG on the Simulator); fails on any claim it cannot check; runs three sabotaged negative controls. Images are judged beyond OCR only when an external model backend is configured | Seconds per run | `journey-qa-report.json` | Hollow steps, claims whose quoted text or numbers are not on that screen, claims too vague to check; clipped or overlapping UI only with an external model backend |

Look first at `--spec`. Running `scripts/journeys --spec` executes the journey headless against the real `vouch-cosigner` binary, records `16` of `17` `Msg` variants and `3/3` `Cmd` variants in `coverage.json` (the one it never sees, `biometricFailed`, is `vouch-test`'s), and writes `code/vouch/SPEC.md`, which begins:

```markdown
# Living Specification

## Alice runs a co-signed vault from her first spend to a lost co-signer

Alice creates a 2-of-2 vault with per-spend, rolling-window and lifetime caps, approves spends behind Face ID with a MAC-tagged co-signature from the live co-signer, meets each policy refusal, sees the rolling window free budget while the lifetime cap holds, and sees the app fail closed when the co-signer process dies.

### Steps

- ✓ Alice creates 'Alice Treasury' with caps '100', '250' per '10' blocks and '300'
- ✓ Face ID and the co-signer approve '60' to 'bc1q-bob' at block '100'
- ✓ '100' to 'bc1q-ops' at block '102' fills '160 of 250', and '100' more at block '109' is 'Refused: exceeds rolling window cap'
- ✓ Amount '0', block '101' after '102', and '101' over the per-spend cap are each turned away, and 'Approved spends' stays '2'
- ✓ At block '110' the first spend has left the window, so '90' to 'bc1q-rollover' makes '190 of 250'
- ✓ At block '130' the window is empty, yet '60' to 'bc1q-drain' is 'Refused: exceeds lifetime vault cap'
- ✓ With the co-signer process stopped, '50' at block '131' fails closed as 'Co-signer unreachable'
```

Because CI runs the journey headless into a scratch path (`scripts/journeys --wire`) and `diff -u`s the generated file against `code/vouch/SPEC.md`, the specification in the repository can never drift out of sync with what the system actually executes.

Now look closely at the third row. In `LeanNative`, Simulator screenshots and screen recordings are not disposable CI attachments you squint at only after a failure. `export-evidence` verifies that both `xcresulttool` and `xcodebuild.log` ended in `** TEST SUCCEEDED **` (marking any disagreement `"contradictory"`), checks that every PNG on disk matches a real XCTest attachment byte-for-byte with SHA-256 hashes, rejects truncated recordings (under half the test duration), and pins `run.json`'s `source.revision` rather than trusting `HEAD` of whatever checkout ran the post-processor. From there, `journey-media` transcodes `videos/journey.mp4` (`H.264`, up to `720p` at `12 fps`) and emits `journey-provenance.json` so your public documentation and product walkthroughs can rebuild straight from CI on every merge. This book's CI does not run `export-evidence` or `journey-media` yet; it uploads the raw bundle `ui-tests` writes, recording included, as a workflow artifact on every run.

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
- Each claim is then checked against its own evidence and nothing else in the bundle: a checkpoint claim against the text of its own snapshot (the visible strings of the `.wire.json` view tree headless; on the Simulator, the text macOS Vision OCR reads in that checkpoint's PNG), a step claim against that step's own recorded DSL actions. Every quoted string must occur in one evidence string; numbers and approval/refusal words outside quotes must occur there word for word and in order. Video frames are not inspected.
- A claim the rules can neither confirm nor refute (nothing quoted, no number, a negation such as `"not"` or `"without"`, or a PNG OCR read nothing from) is reported as **not judged**, and with the heuristic backend that fails the run. `--allow-unjudged` would pass it with a warning; this book's CI never sets it. This is the strict mode [LeanNative #116](https://github.com/LeanNative/leannative/pull/116) introduced. Before it, the default backend matched each number against the whole recorded trace, and checkpoint claims rewritten to be false (`"Approved 500 sats to bc1q-mallory"`, `"Window spend 250 of 0 … drained by Mallory"`) still passed ([leannative #113](https://github.com/LeanNative/leannative/issues/113)). Against today's bundle, all five falsified variants of checkpoint `02-first-spend-approved` we tried fail the run: four as unsupported, and one fluent claim with nothing checkable in it as not judged.

Second, when a multimodal backend is configured (`--backend gemini|anthropic|openai` with the matching key, or a custom `--cmd`), the vision model receives checkpoint PNGs paired with their *exact* checkpoint claims, step claims, and recorded DSL actions—instructed to fail on any clipped text, overlapping controls, unreadable contrast, obscured buttons, or contradiction between the claim and the rendered pixels. The text rules run first and their rejections stand. Without a model backend—the default, and what this book's CI runs—no image is judged beyond the text OCR reads in it.

### 2. The Mandatory Sabotaged Negative Control

Now ask the question from Chapter 1 that separates real gates from theater: **how do we know `journey-qa` can actually fail today?**

Maybe an API wrapper silently swallowed an error and defaulted to `"pass"`. Maybe a prompt tweak made the vision model overly forgiving. Maybe the heuristic text matcher normalized away numbers by mistake. If `journey-qa` only ever runs on passing commits, a broken judge looks identical to a healthy app.

So on **every single invocation** (on by default), after `journey-qa` verifies your real evidence bundle, it builds three **sabotaged copies** of it and runs the same checks on each (and the external backend, when one is active):

- `counterfactual-claim` replaces the first checkpoint's claim with a fixed sentence quoting text and numbers that appear nowhere in the evidence;
- `hollow-step-actions` empties the first step's recorded actions;
- `unsupported-fluent-claim` replaces the first checkpoint's claim with "The word *w* is nowhere on this screen", *w* being a word that is on it: a fluent false sentence with nothing for the text rules to check.

1. If the real bundle **fails**, `journey-qa` fails and reports the defect in your app or journey.
2. If the real bundle **passes**, `journey-qa` runs the sabotaged copies.
3. The text rules must reject the first two and report the third as not judged, never as supported. If any sabotaged copy passes, `journey-qa` exits non-zero and fails CI.

Be exact about what that buys you. On every run, the auditor has to reject a claim quoting text and numbers absent from *that commit's own evidence* and a hollow step, and has to refuse to bless a confident sentence it cannot check, before its pass counts. The control sabotages claim text and an action list, never a screenshot, so it does not show that the auditor would catch a visual defect. Plausible false claims, such as swapped checkpoints or an approval flipped to a refusal, are tested on a fixed bundle in LeanNative's own suite, and above we tried five against Vouch's bundle by hand. One class still passes: the heuristic checks that each quoted value is on the checkpoint's screen, not that it sits beside the label the claim pairs it with. Rewriting checkpoint `04-policy-bouncer-refusals` to say `'Last block' stays '109'` passes, because `109` is still in the Block height field, and so does swapping `05-window-rollover-approved`'s `'Window spend'` and `'Lifetime spend'` values. Binding each claim to its own row is the first item [leannative #113](https://github.com/LeanNative/leannative/issues/113) is still open for.

---

## Where Journeys Stop and Proofs Take Over

It is worth pausing at the end of Chapter 7 to appreciate how cleanly English Journeys and formal proofs divide the work—and how much simpler each side becomes when you stop forcing one tool to do the other's job.

When teams have *only* end-to-end UI tests, they try to brute-force state-space confidence through slow three-minute Simulator scripts, leading to brittle two-hour CI queues that still miss subtle rolling-window boundary sequences. Conversely, when formal-methods projects have *only* proofs, they prove a gorgeous theorem over an abstract transition function while shipping a broken button label, an unhooked Face ID callback in Objective-C, or an unreadable error banner on an iPhone screen.

In Vouch, each loop carries the exact burden it is best suited for:

- **English Journeys, `SPEC.md`, and `journey-qa`** verify *connection, legibility, and glass*: that a real person (or VoiceOver user) can drive the visible English controls of `VouchApp`, cross a real TCP socket to `vouch-cosigner`, fail closed when the server drops offline, produce living `SPEC.md` documentation that never drifts from the code, and render on Simulator glass the text each checkpoint claims (the pixels are judged beyond OCR only when `journey-qa` has an external model backend configured).
- **Formal Invariants (`VouchCore/Proofs.lean`, `WireProofs.lean`, `VouchApp/Spec.lean`) and Differential Fuzzing (`vouch-fuzz`)** verify *universality*: that across every sequence of a million spend requests, every LEB128 boundary, and every interleaved host message, no unauthenticated command ever leaves the phone and no approved spend sequence ever violates `Safe`.

In Chapter 8, we drop one level inward from journeys to examine how source-level branch coverage (`leancov`), Cognitive CRAP, and AST-guided mutation testing keep complex untested branches out of our Lean modules as Vouch grows.
