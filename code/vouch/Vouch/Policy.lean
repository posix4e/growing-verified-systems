/-! # Vouch.Policy: Pure spending-limit state machine

Every co-signing decision in Vouch reduces to a pure transition on `Limits`, `Ledger`, and
`Request`. No clock, socket, database, or key material touches this module.

Block heights are whatever the request claims. This module guarantees the caps relative to
those claimed heights and refuses any height that moves backward; binding a claimed height to
the real chain is the job of the edge that feeds `step`, not of the policy. -/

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

/-- One approved spend: the block it was approved at and how much it moved. -/
structure Spend where
  block : Nat
  amount : Nat
  deriving Repr, DecidableEq

/-- Persistent state tracked by the co-signer between requests. -/
structure Ledger where
  lastBlock : Nat := 0
  recent : List Spend := []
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
/-- Sum of the amounts in a list of spends. -/
def total (spends : List Spend) : Nat :=
  (spends.map (·.amount)).sum

/-- Whether spend `s` still counts against the rolling window at height `now`. A spend expires
once `windowBlocks` blocks have passed; `windowBlocks = 0` means it never expires. -/
def live (lim : Limits) (now : Nat) (s : Spend) : Bool :=
  lim.windowBlocks == 0 || now < s.block + lim.windowBlocks

/-- Rolling-window spend seen at height `now`. -/
def windowSpent (lim : Limits) (l : Ledger) (now : Nat) : Nat :=
  total (l.recent.filter (live lim now))

/-- Evaluate `req` against `lim` and `l`. Refusals never modify the ledger. -/
def step (lim : Limits) (l : Ledger) (req : Request) : Decision :=
  if req.amount == 0 then
    .refused .zeroAmount
  else if req.block < l.lastBlock then
    .refused .blockMovedBackward
  else if req.amount > lim.maxPerRequest then
    .refused .exceedsPerRequest
  else if windowSpent lim l req.block + req.amount > lim.maxPerWindow then
    .refused .exceedsWindow
  else if l.lifetimeSpent + req.amount > lim.maxLifetime then
    .refused .exceedsLifetime
  else
    .approved {
      lastBlock := req.block
      recent := ⟨req.block, req.amount⟩ :: l.recent.filter (live lim req.block)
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

/-- The spends the co-signer actually approves while processing `reqs` from `l`, oldest
first. This is what leaves the vault, whatever the ledger claims to remember. -/
def approvals (lim : Limits) (l : Ledger) : List Request → List Spend
  | [] => []
  | req :: rest =>
    match step lim l req with
    | .approved next => ⟨req.block, req.amount⟩ :: approvals lim next rest
    | .refused _ => approvals lim l rest
-- #endregion apply

end Vouch
