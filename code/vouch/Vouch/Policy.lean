/-! # Vouch.Policy: Pure spending-limit state machine

Every co-signing decision in Vouch reduces to a pure transition on `Limits`, `Ledger`, and
`Request`. No clock, socket, database, or key material touches this module. -/

namespace Vouch

-- #region types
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
-- #endregion types

-- #region evaluate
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
-- #endregion evaluate

-- #region apply
/-- Apply one request to the ledger; refused requests leave the ledger unchanged. -/
def apply (lim : Limits) (l : Ledger) (req : Request) : Ledger :=
  match step lim l req with
  | .approved next => next
  | .refused _ => l

/-- Fold an arbitrary sequence of requests left-to-right from `l`. -/
def run (lim : Limits) (l : Ledger) (reqs : List Request) : Ledger :=
  reqs.foldl (apply lim) l
-- #endregion apply

end Vouch
