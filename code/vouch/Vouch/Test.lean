import Vouch

/-! # Vouch.Test: Pretty tests that double as the living specification (`SPEC.md`) -/

namespace Vouch.Test

structure Rule where
  description : String
  check : Except String Unit

structure Section where
  title : String
  intro : String
  rules : List Rule

def assert (cond : Bool) (msg : String) : Except String Unit :=
  if cond then .ok () else .error msg

def assertEq [BEq α] [Repr α] (label : String) (got expected : α) : Except String Unit :=
  if got == expected then
    .ok ()
  else
    .error s!"{label}: expected {repr expected}, got {repr got}"

def defaultLimits : Limits :=
  { maxPerRequest := 100
  , maxPerWindow := 250
  , windowBlocks := 10
  , maxLifetime := 500 }

def sections : List Section :=
  [ { title := "Approvals and ledger updates"
      intro := "Requests within every bound advance the window and lifetime totals."
      rules :=
        [ { description := "approves a request within all bounds and records its spend"
            check := do
              let req : Request := { amount := 60, block := 100, recipient := "alice" }
              match step defaultLimits {} req with
              | .approved next =>
                assertEq "windowStart" next.windowStart 100
                assertEq "windowSpent" next.windowSpent 60
                assertEq "lifetimeSpent" next.lifetimeSpent 60
              | .refused why => throw s!"unexpected refusal: {repr why}" }
        , { description := "accumulates multiple requests inside the same block window"
            check := do
              let r1 : Request := { amount := 100, block := 10, recipient := "alice" }
              let r2 : Request := { amount := 100, block := 19, recipient := "bob" }
              let final := run defaultLimits {} [r1, r2]
              assertEq "windowStart" final.windowStart 10
              assertEq "windowSpent" final.windowSpent 200
              assertEq "lifetimeSpent" final.lifetimeSpent 200 } ] }
  , { title := "Policy refusals"
      intro := "Any violated rule refuses the request and leaves the ledger untouched."
      rules :=
        [ { description := "refuses a zero-amount request and leaves the ledger unchanged"
            check := do
              let start : Ledger := { windowStart := 10, windowSpent := 40, lifetimeSpent := 40 }
              let req : Request := { amount := 0, block := 10, recipient := "alice" }
              assertEq "decision" (step defaultLimits start req) (.refused .zeroAmount)
              assertEq "applied ledger" (apply defaultLimits start req) start }
        , { description := "refuses a request exceeding the per-request cap"
            check := do
              let req : Request := { amount := 101, block := 10, recipient := "alice" }
              assertEq "decision" (step defaultLimits {} req) (.refused .exceedsPerRequest) }
        , { description := "refuses a request whose cumulative total exceeds the window cap"
            check := do
              let l1 := run defaultLimits {}
                [ { amount := 100, block := 10, recipient := "alice" }
                , { amount := 100, block := 12, recipient := "bob" } ]
              let over : Request := { amount := 60, block := 19, recipient := "carol" }
              assertEq "decision" (step defaultLimits l1 over) (.refused .exceedsWindow)
              assertEq "effectiveWindowSpent" (effectiveWindowSpent defaultLimits l1 19) 200 }
        , { description := "refuses a request whose block height moves backward"
            check := do
              let start : Ledger := { windowStart := 50, windowSpent := 80, lifetimeSpent := 80 }
              let req : Request := { amount := 10, block := 49, recipient := "alice" }
              assertEq "decision" (step defaultLimits start req) (.refused .blockMovedBackward) } ] }
  , { title := "Window resets and lifetime cap"
      intro := "Elapsed block windows reset the rolling budget while preserving the lifetime ceiling."
      rules :=
        [ { description := "resets window spend once windowBlocks have elapsed"
            check := do
              let l1 := run defaultLimits {}
                [ { amount := 100, block := 10, recipient := "alice" }
                , { amount := 100, block := 12, recipient := "bob" } ]
              let nextWin : Request := { amount := 90, block := 20, recipient := "carol" }
              match step defaultLimits l1 nextWin with
              | .approved l2 =>
                assertEq "windowStart" l2.windowStart 20
                assertEq "windowSpent" l2.windowSpent 90
                assertEq "lifetimeSpent" l2.lifetimeSpent 290
              | .refused why => throw s!"unexpected refusal: {repr why}" }
        , { description := "still enforces the lifetime cap across multiple reset windows"
            check := do
              let l := run defaultLimits {}
                [ { amount := 100, block := 10, recipient := "a" }
                , { amount := 100, block := 11, recipient := "b" }
                , { amount := 100, block := 20, recipient := "c" }
                , { amount := 100, block := 21, recipient := "d" }
                , { amount := 80, block := 30, recipient := "e" } ]
              let overLife : Request := { amount := 30, block := 40, recipient := "f" }
              assertEq "lifetimeSpent before refusal" l.lifetimeSpent 480
              assertEq "decision" (step defaultLimits l overLife) (.refused .exceedsLifetime) } ] } ]

def runAll : IO (Nat × Nat × List String) := do
  let mut total := 0
  let mut passed := 0
  let mut failures : List String := []
  let mut lines : List String :=
    [ "# Vouch, as its tests say"
    , ""
    , "Generated directly from `vouch-test --spec`. Every bullet is a checked rule against `Vouch.Policy`."
    , "" ]
  for sec in sections do
    lines := lines ++ [s!"## {sec.title}", "", sec.intro, ""]
    for rule in sec.rules do
      total := total + 1
      match rule.check with
      | .ok () =>
        passed := passed + 1
        lines := lines ++ [s!"- ✓ {rule.description}"]
      | .error err =>
        lines := lines ++ [s!"- ✗ {rule.description} (`{err}`)"]
        failures := failures ++ [s!"{sec.title} :: {rule.description} -> {err}"]
    lines := lines ++ [""]
  pure (passed, total, lines ++ failures)

end Vouch.Test

def main (args : List String) : IO UInt32 := do
  let (passed, total, output) ← Vouch.Test.runAll
  let specMode := args.contains "--spec"
  let specLines := output.take (output.length - (total - passed))
  let failures := output.drop (output.length - (total - passed))
  if specMode then
    for line in specLines do
      IO.println line
    if failures.isEmpty then
      return 0
    else
      for f in failures do
        IO.eprintln s!"FAIL: {f}"
      return 1
  else
    IO.println s!"vouch-test: {passed}/{total} rules passed"
    for f in failures do
      IO.eprintln s!"FAIL: {f}"
    return if failures.isEmpty then 0 else 1
