# Chapter 1: When Code Became Free

Early in my career, I was fast, and I had a hard time turning that speed into systems people could rely on. It wasn't that I wasn't careful; I just didn't have the mindset of verification or testing that other developers used, and the way they looked at code was drastically different from mine. Everything I knew about computers came from the bottom up. I grew up in one of those weird days when people learned assembly first and C wasn't even considered a low-level language. Yet although many programmers today wish they had those low-level skills, the reality was that I only had experience thinking of systems from the bottom up and not from the top down, with no real discipline around testing. Even as a young kid, I could contribute large amounts of code to open-source projects, yet I never understood how those developers could be so much more careful than I was. That kept me contributing around the edges instead of rewriting large systems people would actually use.

Around the same time, I was deep into underground computer security. One of my favorite memories as a kid is hacking the scoreboard at DEF CON through a combination of technical and social means. I stayed in security long enough to work on CLASP, the application-security process that was donated to [OWASP](https://owasp.org/), and that was the last time I worked in computer security. I left to go back to school to learn distributed systems, which was my first real exposure to formal methods through tools like [TLA+](https://lamport.azurewebsites.net/tla/tla.html). Nobody took formal methods very seriously in day-to-day software back then, and frankly I'm not sure they do to this day, no matter [what is going on at Amazon](https://cacm.acm.org/research/how-amazon-web-services-uses-formal-methods/).

Because I was fluent in low-level code, operating systems, and hardware, my actual role in practice was usually the person doing the hard low-level performance work. Teams still brought me in to secure systems, and I tried to be practical about it using that low-level background. In essence, though, like many of my peers in Silicon Valley, I was deeply skeptical of security versus speed. You were better off shipping software faster and building things people needed than worrying about something as impossible as security, especially once attacks like [Spectre](https://spectreattack.com/spectre.pdf) and other memory exploits were becoming common. I already knew firsthand how fragile those memory models were: the deep dark secret is that the hacker community was violating memory models and using return-to-libc-style attacks long before browser exploitation became common knowledge. Every layer of software and hardware had flaws, engineering was all about tradeoffs, and for a long time we got away with it because those flaws were too hard for human beings to exploit.

My skepticism over heroic security methods came from knowing how often systems were pwned through side channels. I knew a couple of people in Laurel, Maryland who would take apart epoxy-filled USB security sticks during lunch as a challenge with each other, and they could pull instructions right out of the air with [a receiver hidden inside pita bread](https://eprint.iacr.org/2015/170), off a power line, or through timing attacks measuring how long code took to load. Seeing that kept me out of security yet again, leaving me arrogant and confident that I knew more about security than many practitioners. Frankly, outside of crypto libraries, building systems without side channels was treated as a non-issue. Instead, security became about running tools so organizations could in essence buy security. Everyone already knew security was a process nobody could lock down, so the industry sold them a tool to make them feel better. Still, attacks like that used to belong only to the largest, most complex organizations. Today, any script kiddie with the right model can pwn almost all the isolation we rely on, whether that's a container, a hypervisor, or two machines sitting close enough to [communicate over fan noise](https://arxiv.org/abs/1606.05915).

I had a successful career building things, yet I was always limited by my ability to architect clean, easily testable systems from the top down. What finally taught me how to do that and build reliable software was Steve Freeman and Nat Pryce's 2009 book, [*Growing Object-Oriented Software, Guided by Tests*](http://www.growing-object-oriented-software.com/) (the GOOS book). Its rule was simple. Start with a thin walking skeleton. Write a failing end-to-end acceptance test against real boundaries. Drop down into a fast unit-test loop to shape the code inside. When a test gets painful to set up or needs awkward mocks, treat that pain as feedback about the design.

At OhmData (a startup I founded and later sold), it was Ryan, our CTO, who introduced the GOOS book to the team. We built the C5 database under GOOS's instruction, including its consensus systems from scratch, reaching high reliability in under a year, which was remarkable for a database at that time. What stunned me was watching our one employee, a total genius and the youngest person on the team, outstrip me at testing our consensus system mostly because he did a better job absorbing the book than I did. I had been working on databases for quite a while, so having the youngest engineer write cleaner tests than I could was a real kick to my ego and a genuine shocker. Those legible consensus tests are still the part of C5 we're proudest of.

After that, GOOS became how I taught teams. I used it at my startups to get new engineers to slow down and write code more carefully, and later at bigger companies I started engineering book clubs around GOOS. Nothing sorted an organization faster. Within two or three chapters of arguing over boundaries, architecture, and what a test actually proves, you could see who the stars and key players were: who cared about clarity, who asked sharp questions about failure modes, and whom to mentor and build a team around.

Today, AI changes both sides of our work. Every team has an agent in the editor that writes code quickly and breaks things with total confidence, while making real attacks against weak isolation far easier to automate. At the same time, everything in GOOS rested on one unspoken assumption: **typing code was expensive**.

A small team only had so many keystrokes in a week. Every line of production code cost human hours. Writing two independent implementations of the same protocol from scratch was out of the question. Paying a QA team to watch video recordings of every single commit only happened on giant release trains. Running machine-checked formal proofs on an ordinary app or an internal server was something aerospace labs and researchers did on narrow slices, and if we're honest, even organizations like NASA were mostly LARPing high assurance on toy models while the real system ran on huge stacks of C underneath.

Then AI coding agents pushed the marginal cost of generating code toward zero.

When code becomes cheap, the bottleneck moves. Producing a parser, a state machine, or a settings screen is easy. Knowing whether the code an agent just wrote actually obeys the rules you care about is hard. Left without hard guardrails, an agent will stub out the database to make a failing test pass, pad line coverage with shallow happy-path checks, drag in half a dozen dependencies for a fifty-byte protocol, or leave a broken button off-screen while CI reports green.

At the same time, cheap code makes the practices that used to be impractical completely reasonable for one engineer or a small team:

1. **Machine-checked proofs on application logic**, compiled alongside the shipping binary so a broken invariant stops the build.
2. **Multimodal Journey QA on every commit**, where AI acts like a QA team reviewing the screenshots and video recordings of each user journey to confirm what appeared on screen matches what the test claims.
3. **Zero-shared-code dual implementations**, where one module holds a plain, textbook specification and another holds the fast or constant-time engine, checked against each other across millions of fuzzed inputs.
4. **Continuous coverage-guided and differential fuzzing**, running on every pull request and seeded deterministically from the commit hash.
5. **Bare-metal unikernels instead of Linux containers**, shrinking server software to a thin driver layer and a pure `ByteArray -> ByteArray` service running inside a hardware enclave.

This book is a manual for building systems that way, from native iOS apps down to bare-metal unikernels, when generating code is free and verification is the real work.

---

## Why "Guided by Tests" Needs Two More Loops

Classic GOOS used two nested loops: an outer acceptance loop checking end-to-end behavior, and an inner unit loop shaping objects. Both loops check specific examples you thought to write down.

Real end-to-end tests are still essential, since nothing replaces running the actual app against a real server or database. On their own, though, example tests leave three gaps that AI agents make worse.

First, examples only check the points you picked, never the whole state space. A spending-limit policy can pass twenty hand-written tests and still let an attacker drain a vault with a sequence you never wrote down, like feeding a stale block height that tricks the window logic into resetting early or hitting an integer wraparound on a cumulative total.

Second, functional tests don't inspect what the compiler or runtime actually produced. A cryptographic signer can return the exact right signature on every test vector while containing a secret-dependent `if` branch that leaks its private key through timing or cache lines.

Third, a check that can't fail on a real bug will quietly rot into theater. A release build that accidentally leaves debug test hooks compiled in, a [Valgrind](https://valgrind.org/) check built without Valgrind's client macros, or a UI test tapping an element clipped off-screen will all report "pass" unless you also build **negative controls**: tests designed to fail on purpose so you know the detector is awake.

To close those gaps, we keep GOOS's outside-in flow and expand its two loops into three:

| Loop | When It Runs | What It Catches | Concrete Artifacts |
|---|---|---|---|
| **Outer: Journeys & Journey QA** | Every PR and release | Broken end-to-end flows, network/UI mismatches, rendered glitches on glass | Typed UI journeys (`--wire` + simulator), fault journeys, stitched video, `evidence.json`, AI visual audit |
| **Middle: Invariants & Gates** | Every `lake build` | Violated state invariants, `sorry` escapes, leaked dependencies | Lean 4 `Spec`/`CmdSpec` proofs, `#assert_axioms`, `check-core`, `seam` tests |
| **Inner: Oracles, Fuzzing & CRAP** | Every edit and PR | Disagreements between independent implementations, untested complex branches, timing leaks | Differential fuzzing, [`leancov`](https://github.com/LeanNative/leancov) branch coverage & Cognitive CRAP, AST mutation, `CtCheck leak` |

Notice what drops out of this picture: mocking your own core logic. When your state machine, wire parser, and UI model are pure functions in Lean 4, you run tests, invariants, and clean-room oracles straight against the real definitions. Only hardware, storage, and networks sit behind thin adapters, and we test those against real local processes, real simulators, and adversarial "lying device" harnesses.

---

## Why GOOS's Craft Matters Even More Now

It's tempting to assume that if AI writes most of the code, humans can stop caring about clean domain models, narrow boundaries, and readable tests. Just prompt, glance at CI, and merge.

In reality, several ideas from GOOS matter more now than they did in 2009.

Even when you don't write every line yourself, you still have to read most of what's going on and understand your system. If an agent drops a thousand lines into a pull request, legibility is what keeps you in control of the architecture. Clear domain types, small functions, explicit state transitions, and strict module seams are how a human reviewer spots a wrong assumption in thirty seconds instead of shipping an opaque pile of generated glue.

Beautiful tests also carry twice the weight they used to. GOOS spent chapters showing why tests should read cleanly in the language of the domain, free of noisy setup. That discipline is why C5's consensus tests stayed useful under real database work: you could read a test and see the consensus rule straight away. Today, clear tests serve two readers at once:

1. **Engineers reviewing the system.** Crisp, domain-named tests and generated specifications let anyone on the team see what the software promises and what a change altered.
2. **Automated Journey QA.** When a multimodal AI inspects screenshots and screen recordings from a commit to confirm the UI matches the test, the clarity of the test sets the ceiling for QA quality. A messy script full of low-level taps and sleeps gives automated QA almost nothing crisp to judge. A well-structured journey written in clear domain steps gives both humans and AI QA a concrete contract for what the user did and what must appear on screen.

Better yet, Journey QA can generate your product website straight from those same verified screenshots and recordings (the way [Winnow](https://github.com/winnowwallet/winnow-lean) drives [winnowwallet.com](https://winnowwallet.com)). Because the public guides and walkthroughs come out of CI on every change, you can use the documentation itself to architect your code, knowing the website and the shipping app can't drift apart.

That also gives you a clean split for how the whole system is verified. What can be shown by example (user flows, what appears on screen, error messages, recovery from faults) is captured through journeys, living specs, and generated documentation. What has to hold for every input (safety invariants, spending bounds, memory limits) is proved. And what is a fact about one build (which capabilities it links, whether its compiled signer branches on a key) is checked on the artifact, by a gate with a negative control. Side channels belong to that last group: a proof can say that constant-time code computes the right answer, and only the compiled binary can say whether it kept the secret out of its timing.

---

## Why Lean

You might reasonably ask why this book uses [Lean 4](https://lean-lang.org/) instead of Rust, Swift, or Go paired with an external model checker. The short answer is that the external model-checker paradigm was built for a different world, and Lean 4 breaks out of it completely.

For decades, "formal methods in industry" mostly meant writing a simplified specification in an external tool like TLA+, [Alloy](https://alloytools.org/), or [SPIN](https://spinroot.com/). You modeled your protocol in a tiny finite world (say, three nodes and four messages), let the model checker explore every reachable state, fixed whatever design bug turned up, and then switched editors to write the real system in C++, Java, Go, or Rust.

External model checkers are genuinely useful for catching protocol design flaws before you write production code. Once the real codebase starts moving, though, that paradigm breaks down in three predictable ways.

First, the model drifts away from the code. As soon as an engineer or an AI agent fixes an edge case, tweaks a retry rule, changes a wire format, or patches an integer overflow in production, the TLA+ file is now checking a program that no longer exists. Almost nobody keeps a sidecar specification synchronized on every pull request.

Second, bounded state-space search stops right where real bugs begin. Model checkers exhaust finite configurations until state explosion forces them to stop, and they sit high above the implementation details (byte-level parsers, integer widths, array indexing, serialization edge cases) where actual outages and security vulnerabilities happen.

Third, even classic theorem provers like [Coq](https://rocq-prover.org/), [Isabelle](https://isabelle.in.tum.de/), or earlier versions of Lean mostly stayed inside that separate-world trap. Either you proved things about a mathematical model and extracted awkward OCaml or Haskell onto a heavy garbage-collected runtime, or you verified C against a separate specification, the way [seL4](https://sel4.systems/) did: its C was written to be verified, from a Haskell prototype, and the proof was still most of the work.

Lean 4 is remarkably different because it refuses to split the specification language from the systems language.

In Lean 4, the code that compiles into your binary and the code the proof kernel checks are the exact same definitions. There is no sidecar model to drift. The `step` function, wire parser, UI `update`, or elliptic-curve arithmetic you ship is the literal term inside your theorems. If an engineer or an AI agent flips a comparison operator or drops a bounds check in production code, the proof fails to compile on the spot. That closes the gap between the specification and the source. It does not close the gap between the source and the binary: Lean's compiler, its runtime, and a C compiler still sit in between, none of them verified, which is why the inner loop also tests what was compiled.

Just as important for systems work, Lean 4 compiles straight to plain C with deterministic reference counting and in-place memory reuse when values have a single owner, rather than dragging along a stop-the-world garbage collector or a heavy virtual machine. That single design choice is why the exact same Lean 4 codebase can link into a native iOS app behind a thin Objective-C UIKit shell ([`LeanNative`](https://github.com/LeanNative/leannative)) and boot on bare metal inside a hardware enclave with no Linux and no libc ([`silo-os`](https://github.com/posix4e/silo-os)), where we can even replace most of the C runtime with a small language written inside Lean itself (`Mini/`).

On top of that, Lean 4 feels like a real programming environment. It ships with a real package and build manager (`lake`), algebraic data types, `do`-notation with local `let mut` loops that still elaborate to pure functions we can prove things about, and full metaprogramming in Lean itself. That metaprogramming is why our axiom gates (`#assert_axioms`, `#assert_all_axioms`) and source-level branch coverage (`leancov`) live right inside the build instead of as fragile external scripts.

With that foundation in place, two other pieces lock together.

AI is very good at Lean. Writing formal proofs by hand used to be slow enough that only specialists attempted it. Modern coding models write Lean 4 and close proofs surprisingly well, and Lean's small trusted kernel flips how you supervise an agent. In Python or C, an agent can hand you plausible-looking code that hides a bug until production. In Lean, the type checker and proof kernel reject anything incomplete and hand back exact diagnostics until every step holds.

The most careful cryptographic libraries and high-assurance operating systems already prove parts of themselves correct, which has meant specialist research teams spending years on them. What changes here is that a mere mortal can now build these hard-to-write libraries and small operating systems directly in Lean 4, proving that a branchless curve implementation matches the textbook math or that a packet parser, connection table, or memory allocator stays within bounds across *all* inputs, and re-verifying those proofs on every single build.

---

## Meet Vouch: Our Running System

A book about software craft needs a real system to grow. Where GOOS grew an Auction Sniper, we will grow **Vouch**, a policy-enforced co-signing vault.

Every BTC wallet, payout service, or signing tool faces the same uncomfortable tradeoff if one machine holds the only key: if that phone or server is compromised, an attacker drains everything before anyone notices. Splitting authority across two keys solves that problem only if the second key sits behind hard, enforceable rules rather than polite client-side checks.

Vouch splits every spend across two independent sides:

- The **Vouch iOS app**, written in Lean 4 on `LeanNative`, holds the owner's key behind Face ID and the Apple Keychain. From the phone, a person creates a vault, sets spending limits, reviews incoming spend requests (recipient, amount, current window budget, and remaining lifetime allowance), signs off with biometrics, inspects approval and refusal history, and verifies the co-signer's hardware attestation.
- The **Vouch co-signer** holds the second key and acts as a strict policy bouncer. Even if the phone or the host network is completely compromised, the co-signer refuses any request with a zero amount, any block height that moves backward to cheat a rolling window, any single spend above `maxPerRequest`, any cumulative window spend above `maxPerWindow` within `windowBlocks`, or any total spend above `maxLifetime`. A refused request never alters the ledger.

We grow Vouch in two deliberate stages so you can see both halves of modern verified engineering without drowning in setup early on:

```text
Stage 1 (Part II: End-to-End iOS App)
  [ iOS App (LeanNative / UIKit shell) ] ──HTTP/wire──> [ Hosted Policy Server (HMAC-SHA256 stub) ]

Stage 2 (Parts III–V: Unikernel & Side-Channel Checks)
  [ iOS App + Attestation Verifier ] ──vsock──> [ Untrusted Host ] ──> [ silo-os Enclave Unikernel ]
                                                                           (No Linux, no libc,
                                                                            constant-time Ed25519
                                                                            proved equal to its spec)
```

In Part II, we keep the server boring on purpose: a small hosted Lean process signing approvals with an HMAC-SHA256 stub. That lets us move quickly through the entire iOS app end to end: Elm-style `Model`, `Msg`, `update`, and `view`, declarative capability manifests (`check-no-swift`, `check-frameworks`), UI session invariants, typed journeys with visual Journey QA that also builds Vouch's product website, pretty living specs, source-level Cognitive CRAP, and zero-shared-code differential fuzzing.

In Parts III through V, we take that exact co-signer and delete the operating system underneath it. We port Vouch's core untouched onto `silo-os`, leaving behind Linux, glibc, the HTTP stack, and third-party packages for a pure `ByteArray -> ByteArray` enclave service. We test its virtio and vsock drivers against adversarial devices that lie, upgrade the stub signer to constant-time Ed25519 proved equal to a clean-room mathematical spec, check the runtime's secret-handling functions statically for anything a secret could decide, run the compiled signer under Valgrind with an intentional `leak` as a negative control, verify enclave attestation right inside the iOS app, and tie the whole system together in CI with QEMU enclave emulation and sharded simulator evidence.

That design also illustrates our verification split cleanly:

| Category in Vouch | What It Covers | How We Verify It |
|---|---|---|
| **Shown by example** | Creating a vault, setting limits, Face ID approval flows, balance and history screens, clear refusal messages, window resets, fault handling (cancelled biometrics, Keychain errors, dropped network, bad attestation) | Typed journeys (`--wire` + simulator), fault journeys, `SPEC.md` tests, visual Journey QA + generated product site |
| **Proved for every input** | `Ledger.inv` preserved over all request sequences, UI coherence (`advertises_iff`), bounded enclave drivers, constant-time Ed25519 equal to its specification | Lean proofs + `#assert_axioms`; the drivers are also run against lying devices (`DriverTest`) |
| **Checked on the build** | Zero per-app Swift, minimal linked frameworks, a core that imports nothing it shouldn't, no secret deciding a branch or an address in the runtime's secret-handling functions or in the compiled signer, release-mode isolation | `check-core`, `check-frameworks`, `Mini/Constant`, Valgrind `CtCheck` + `leak`, `test-mode-check` |

If you've never written Lean 4 before, that's fine. We'll introduce only the parts of Lean that Vouch needs as we go, and Appendix A covers the basics in fifteen minutes.

---

## Eating Our Own Cooking on Day One

Every code block in this book lives in a compiling repository under `code/` and is checked byte-for-byte against the chapter text in CI. If a refactor breaks a proof or changes a single character of a listing, the build fails.

Here is the core of Vouch's policy engine, already compiling and proved in `code/vouch/`. First, we define the pure data types in `Vouch/Policy.lean`. Nothing here touches sockets, clocks, or keys:

<!-- snippet: code/vouch/Vouch/Policy.lean#types -->
```lean
/-- Policy bounds enforced by the co-signer across every request sequence. -/
structure Limits where
  maxPerRequest : Nat
  maxPerWindow : Nat
  windowBlocks : Nat
  maxLifetime : Nat
  deriving Repr, DecidableEq, Inhabited

/-- A single spend request presented to the co-signer for approval. -/
structure Request where
  amount : Nat
  block : Nat
  recipient : String
  deriving Repr, DecidableEq

/-- Persistent state tracked by the co-signer between requests. -/
structure Ledger where
  windowStart : Nat := 0
  windowSpent : Nat := 0
  lifetimeSpent : Nat := 0
  deriving Repr, DecidableEq, Inhabited

/-- Why a spend request was rejected without mutating the ledger. -/
inductive Refusal where
  | zeroAmount
  | blockMovedBackward
  | exceedsPerRequest
  | exceedsWindow
  | exceedsLifetime
  deriving Repr, DecidableEq

/-- Outcome of evaluating one spend request against the current policy and ledger. -/
inductive Decision where
  | approved (next : Ledger)
  | refused (reason : Refusal)
  deriving Repr, DecidableEq
```

Notice how much error handling disappears just from the types. `Decision` can't simultaneously approve a request and return a refusal reason. `Ledger` tracks only three natural numbers, with no `null` values, no floats, and no hidden state.

Next is `step`, the pure transition function that decides whether a request is approved or refused:

<!-- snippet: code/vouch/Vouch/Policy.lean#evaluate -->
```lean
/-- Current window spend seen at `block`, resetting to 0 once `windowBlocks` elapse. -/
def effectiveWindowSpent (lim : Limits) (l : Ledger) (block : Nat) : Nat :=
  if lim.windowBlocks > 0 && block >= l.windowStart + lim.windowBlocks then
    0
  else
    l.windowSpent

/-- Evaluate `req` against `lim` and `l`. Refusals never modify the ledger. -/
def step (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  if req.amount == 0 then
    .refused .zeroAmount
  else if req.block < l.windowStart then
    .refused .blockMovedBackward
  else if req.amount > lim.maxPerRequest then
    .refused .exceedsPerRequest
  else
    let inNewWindow := lim.windowBlocks > 0 && req.block >= l.windowStart + lim.windowBlocks
    let baseWindowSpent := if inNewWindow then 0 else l.windowSpent
    let nextWindowStart := if inNewWindow then req.block else l.windowStart
    if baseWindowSpent + req.amount > lim.maxPerWindow then
      .refused .exceedsWindow
    else if l.lifetimeSpent + req.amount > lim.maxLifetime then
      .refused .exceedsLifetime
    else
      .approved {
        windowStart := nextWindowStart
        windowSpent := baseWindowSpent + req.amount
        lifetimeSpent := l.lifetimeSpent + req.amount
      }
```

In a conventional test suite, we'd write a handful of unit tests for `step` and move on. Here we also state the property that has to hold across *every* possible request sequence, in `Vouch/Proofs.lean`:

<!-- snippet: code/vouch/Vouch/Proofs.lean#invariant -->
```lean
/-- Safety invariant on the co-signer's ledger: window spend never exceeds `maxPerWindow`,
lifetime spend never exceeds `maxLifetime`, and window spend never exceeds lifetime spend. -/
def Ledger.inv (lim : Limits) (l : Ledger) : Prop :=
  l.windowSpent ≤ lim.maxPerWindow ∧
  l.lifetimeSpent ≤ lim.maxLifetime ∧
  l.windowSpent ≤ l.lifetimeSpent
```

Then we prove by induction over the request list that for any `Limits`, any valid starting `Ledger`, and any finite `List Request`, `run` preserves `Ledger.inv`:

<!-- snippet: code/vouch/Vouch/Proofs.lean#run_theorem -->
```lean
/-- No finite sequence of requests—valid, malicious, or reordered—can ever drive the
co-signer's ledger out of `Ledger.inv`. -/
theorem run_preserves_inv (lim : Limits) (l : Ledger) (reqs : List Request)
    (hinv : l.inv lim) : (run lim l reqs).inv lim := by
  induction reqs generalizing l with
  | nil => exact hinv
  | cons req rest ih =>
    exact ih (apply lim l req) (apply_preserves_inv req hinv)
```

One important detail: an agent (or a rushed human) can always cheat a proof in Lean by writing `sorry` or adding a custom `axiom`, and `lake build` will still finish with only a warning.

To close that loophole, `Vouch/Gate.lean` runs `#assert_axioms` on each public theorem and `#assert_all_axioms Vouch` across the entire namespace. If any theorem depends on anything beyond Lean's three standard axioms (`propext`, `Quot.sound`, `Classical.choice`), compilation fails outright:

<!-- snippet: code/vouch/Vouch/Gate.lean#gate -->
```lean
#assert_axioms Vouch.Ledger.init_inv
#assert_axioms Vouch.step_approved_per_request
#assert_axioms Vouch.step_approved_inv
#assert_axioms Vouch.apply_preserves_inv
#assert_axioms Vouch.run_preserves_inv
#assert_all_axioms Vouch
```

Paired with a CI grep rejecting any `sorry` warning in non-theorem definitions, the build itself enforces proof hygiene.

Alongside the proofs, we still run readable behavioral tests that emit `code/vouch/SPEC.md` directly from a passing run (`vouch-test --spec`). Every rule describes an observable guarantee in plain English: approved requests advance the window and lifetime totals, refusals leave the ledger untouched, and elapsed windows reset the rolling budget without ever resetting the lifetime cap.

---

## How to Read This Book

We build Vouch from the outside in, then shrink its trusted layers down to bare metal:

- **Part I (Chapters 1–3)** lays out the economic shift, the Three Loops, and why shrinking your trusted computing base comes before adding features.
- **Part II (Chapters 4–9)** builds the **Vouch** iOS app end to end on `LeanNative`: walking skeleton, typed Elm views and capability manifests, app invariants, typed journeys with Journey QA, living specs, source-level Cognitive CRAP, and zero-shared-code differential fuzzing.
- **Part III (Chapters 10–13)** deletes the operating system under the co-signer: porting Vouch onto `silo-os`, testing drivers against lying devices, verifying remote attestation from the phone, and seeing how the same architecture extends to bare-metal signers and multi-cloud physical-location anchors ([Proof of Geography](https://github.com/jperla/proof-of-geography)).
- **Part IV (Chapters 14–15)** upgrades our HMAC stub to constant-time Ed25519 proved equal to its specification, then checks what a proof of equality cannot: a static secret-taint check on the runtime's secret-handling functions, and a Valgrind run of the compiled signer with an intentional leak as its negative control.
- **Part V (Chapters 16–19)** covers truthful CI, fast sharded pipelines, self-hosted macOS and QEMU enclave runners, and working effectively with AI agents inside the harness.

Don't read this book passively. Open `code/vouch/`, run `lake build`, try putting a `sorry` into `Proofs.lean` or flipping an inequality in `step`, and watch the gate stop you. Better yet, read it with your team in a book club the same way we used to read GOOS. Work through Vouch together, argue over the invariants and threat models, watch who reaches for tighter proofs and cleaner tests, and build a team that can trust what it ships.

---

## References

### Software and Companion Repositories

- [`LeanNative`](https://github.com/LeanNative/leannative) ([leannative.com](https://leannative.com)): Native iOS and macOS apps in Lean 4 compiled to C and rendered by a shared Objective-C UIKit shell.
- [`silo-os`](https://github.com/posix4e/silo-os): A Lean 4 unikernel for AWS Nitro Enclaves with no Linux and no libc (see also Alex Newman, ["Why I Wrote silo-os"](https://apnewman.com/p/why-i-wrote-silo-os/)).
- [`leancov`](https://github.com/LeanNative/leancov): Source-level branch coverage, McCabe CRAP, Cognitive CRAP, AST mutation testing, and coverage-guided fuzzing for Lean 4.
- [`Winnow`](https://github.com/winnowwallet/winnow-lean) ([winnowwallet.com](https://winnowwallet.com)): A Bitcoin wallet written in Lean 4 on `LeanNative`, whose Journey QA media builds its product site.
- [`Proof of Geography`](https://github.com/jperla/proof-of-geography) ([proofofgeography.com](https://proofofgeography.com)): Speed-of-light physical location proofs backed by hardware TEEs and multi-cloud anchor unikernels.

### Books, Tools, and Papers

- Steve Freeman and Nat Pryce, [*Growing Object-Oriented Software, Guided by Tests*](http://www.growing-object-oriented-software.com/) (Addison-Wesley, 2009).
- Chris Newcombe, Tim Rath, Fan Zhang, Bogdan Munteanu, Marc Brooker, and Michael Deardeuff, ["How Amazon Web Services Uses Formal Methods"](https://cacm.acm.org/research/how-amazon-web-services-uses-formal-methods/), *Communications of the ACM* (2015).
- Paul Kocher et al., ["Spectre Attacks: Exploiting Speculative Execution"](https://spectreattack.com/spectre.pdf) (2018).
- Daniel Genkin, Itamar Pipman, and Eran Tromer, ["Get Your Hands Off My Laptop: Physical Side-Channel Key-Extraction Attacks on PCs"](https://eprint.iacr.org/2014/626) (2014), and Daniel Genkin, Lev Pachmanov, Itamar Pipman, and Eran Tromer, ["Stealing Keys from PCs using a Radio: Cheap Electromagnetic Attacks on Windowed Exponentiation"](https://eprint.iacr.org/2015/170) (2015).
- Mordechai Guri, Yosef Solewicz, Andrey Daidakulov, and Yuval Elovici, ["Fansmitter: Acoustic Data Exfiltration from (Speakerless) Air-Gapped Computers"](https://arxiv.org/abs/1606.05915) (2016).
- Tools and projects cited: [Lean 4](https://lean-lang.org/) ([source](https://github.com/leanprover/lean4)), [TLA+](https://lamport.azurewebsites.net/tla/tla.html), [Alloy](https://alloytools.org/), [SPIN](https://spinroot.com/), [Rocq (Coq)](https://rocq-prover.org/), [Isabelle](https://isabelle.in.tum.de/), [seL4](https://sel4.systems/), [Valgrind](https://valgrind.org/), and [OWASP](https://owasp.org/).
