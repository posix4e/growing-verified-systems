import Vouch.Policy

/-! # VouchCore.Policy: Pure spending-limit state machine seam

Re-exports the zero-I/O, zero-UI policy core under `VouchCore` so the co-signer, iOS app, and
future `silo-os` enclave share one verified state machine while `Vouch/Policy.lean` preserves
Chapter 1's snippet anchors. -/

namespace VouchCore

export Vouch (
  Limits
  Request
  Spend
  Ledger
  Refusal
  Decision
  total
  live
  windowSpent
  step
  apply
  run
  approvals
)

end VouchCore
