import Vouch.Policy

/-! # Vouch.Proofs: Invariants preserved across every request sequence -/

namespace Vouch

-- #region invariant
/-- Safety invariant on the co-signer's ledger: window spend never exceeds `maxPerWindow`,
lifetime spend never exceeds `maxLifetime`, and window spend never exceeds lifetime spend. -/
def Ledger.inv (lim : Limits) (l : Ledger) : Prop :=
  l.windowSpent ≤ lim.maxPerWindow ∧
  l.lifetimeSpent ≤ lim.maxLifetime ∧
  l.windowSpent ≤ l.lifetimeSpent
-- #endregion invariant

private theorem step_approved_fields {lim : Limits} {l : Ledger} {req : Request} {next : Ledger}
    (h : step lim l req = .approved next) :
    req.amount > 0 ∧
    req.amount ≤ lim.maxPerRequest ∧
    next.windowSpent ≤ lim.maxPerWindow ∧
    next.lifetimeSpent = l.lifetimeSpent + req.amount ∧
    next.lifetimeSpent ≤ lim.maxLifetime ∧
    (next.windowSpent = req.amount ∨ next.windowSpent = l.windowSpent + req.amount) := by
  unfold step at h
  by_cases h0 : req.amount == 0
  · simp [h0] at h
  · have hpos : req.amount > 0 := by
      cases hAmt : req.amount with
      | zero => simp [hAmt] at h0
      | succ _ => omega
    by_cases hblk : req.block < l.windowStart
    · simp [h0, hblk] at h
    · by_cases hreq : req.amount > lim.maxPerRequest
      · simp [h0, hblk, hreq] at h
      · have hle : req.amount ≤ lim.maxPerRequest := Nat.le_of_not_lt hreq
        by_cases hnew : (lim.windowBlocks > 0 && req.block >= l.windowStart + lim.windowBlocks) = true
        · by_cases hwinCap : req.amount > lim.maxPerWindow
          · simp [h0, hblk, hreq, hnew, hwinCap] at h
          · by_cases hlifeCap : l.lifetimeSpent + req.amount > lim.maxLifetime
            · simp [h0, hblk, hreq, hnew, hwinCap, hlifeCap] at h
            · simp [h0, hblk, hreq, hnew, hwinCap, hlifeCap] at h
              cases h
              exact ⟨hpos, hle, Nat.le_of_not_lt hwinCap, rfl, Nat.le_of_not_lt hlifeCap, Or.inl (by simp)⟩
        · by_cases hwinCap : l.windowSpent + req.amount > lim.maxPerWindow
          · simp [h0, hblk, hreq, hnew, hwinCap] at h
          · by_cases hlifeCap : l.lifetimeSpent + req.amount > lim.maxLifetime
            · simp [h0, hblk, hreq, hnew, hwinCap, hlifeCap] at h
            · simp [h0, hblk, hreq, hnew, hwinCap, hlifeCap] at h
              cases h
              exact ⟨hpos, hle, Nat.le_of_not_lt hwinCap, rfl, Nat.le_of_not_lt hlifeCap, Or.inr rfl⟩

theorem Ledger.init_inv (lim : Limits) : Ledger.inv lim {} := by
  simp [Ledger.inv]

theorem step_approved_per_request {lim : Limits} {l : Ledger} {req : Request} {next : Ledger}
    (h : step lim l req = .approved next) :
    req.amount > 0 ∧ req.amount ≤ lim.maxPerRequest :=
  let ⟨hpos, hle, _⟩ := step_approved_fields h
  ⟨hpos, hle⟩

theorem step_approved_inv {lim : Limits} {l : Ledger} {req : Request} {next : Ledger}
    (hinv : l.inv lim) (h : step lim l req = .approved next) :
    next.inv lim := by
  rcases hinv with ⟨_, _, hwl⟩
  rcases step_approved_fields h with ⟨_, _, hwin, hlifeEq, hlife, hwinEq⟩
  refine ⟨hwin, hlife, ?_⟩
  rcases hwinEq with h1 | h2 <;> omega

theorem apply_preserves_inv {lim : Limits} {l : Ledger} (req : Request)
    (hinv : l.inv lim) : (apply lim l req).inv lim := by
  unfold apply
  cases h : step lim l req with
  | approved next => exact step_approved_inv hinv h
  | refused _ => exact hinv

theorem apply_lifetime_monotone (lim : Limits) (l : Ledger) (req : Request) :
    l.lifetimeSpent ≤ (apply lim l req).lifetimeSpent := by
  unfold apply
  cases h : step lim l req with
  | refused _ => exact Nat.le_refl _
  | approved next =>
    dsimp only
    rcases step_approved_fields h with ⟨_, _, _, hlifeEq, _⟩
    omega

-- #region run_theorem
/-- No finite sequence of requests—valid, malicious, or reordered—can ever drive the
co-signer's ledger out of `Ledger.inv`. -/
theorem run_preserves_inv (lim : Limits) (l : Ledger) (reqs : List Request)
    (hinv : l.inv lim) : (run lim l reqs).inv lim := by
  induction reqs generalizing l with
  | nil => exact hinv
  | cons req rest ih =>
    exact ih (apply lim l req) (apply_preserves_inv req hinv)
-- #endregion run_theorem

end Vouch
