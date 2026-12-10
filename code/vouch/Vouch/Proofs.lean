import Vouch.Policy

/-! # Vouch.Proofs: What no request sequence can make the co-signer approve

The theorems here are stated over `approvals`, the spends that actually leave the vault, and
never over the ledger's own bookkeeping. A co-signer that approved everything and recorded
nothing would keep a tidy ledger and still fail every one of them. -/

namespace Vouch

-- #region spec
/-- Whether a spend approved at `s.block` falls inside the `windowBlocks`-long window ending
at height `h`. -/
def covers (lim : Limits) (h : Nat) (s : Spend) : Bool :=
  decide (s.block ≤ h) && live lim h s

/-- What must never break, for a list of approved spends in approval order. -/
structure Safe (lim : Limits) (spends : List Spend) : Prop where
  /-- Every approved spend is non-zero and within the per-request cap. -/
  perRequest : ∀ s ∈ spends, 0 < s.amount ∧ s.amount ≤ lim.maxPerRequest
  /-- Approved block heights never move backward. -/
  monotone : spends.Pairwise (·.block ≤ ·.block)
  /-- The window ending at any height `h` holds at most `maxPerWindow`. -/
  window : ∀ h, total (spends.filter (covers lim h)) ≤ lim.maxPerWindow
  /-- Everything ever approved stays within `maxLifetime`. -/
  lifetime : total spends ≤ lim.maxLifetime
-- #endregion spec

/-! ## Sums over spends -/

@[simp] theorem total_nil : total [] = 0 := rfl

@[simp] theorem total_cons (s : Spend) (xs : List Spend) :
    total (s :: xs) = s.amount + total xs := by
  simp [total]

@[simp] theorem total_append (xs ys : List Spend) :
    total (xs ++ ys) = total xs + total ys := by
  simp [total]

theorem total_filter_le_of_imp {p q : Spend → Bool} (xs : List Spend)
    (hpq : ∀ s, p s = true → q s = true) :
    total (xs.filter p) ≤ total (xs.filter q) := by
  induction xs with
  | nil => simp
  | cons x xs ih =>
    by_cases hp : p x = true
    · have hq := hpq x hp
      simp [hp, hq]
      exact ih
    · by_cases hq : q x = true
      · simp [hp, hq]
        omega
      · simp [hp, hq]
        exact ih

theorem live_of_le {lim : Limits} {b now : Nat} {s : Spend} (hle : b ≤ now)
    (h : live lim now s = true) : live lim b s = true := by
  simp [live] at h ⊢
  omega

theorem filter_live_filter_live {lim : Limits} {b now : Nat} (hle : b ≤ now) (xs : List Spend) :
    (xs.filter (live lim b)).filter (live lim now) = xs.filter (live lim now) := by
  rw [List.filter_filter]
  apply List.filter_congr
  intro s _
  by_cases h : live lim now s = true
  · simp [h, live_of_le hle h]
  · simp [h]

/-! ## The ledger remembers exactly what was approved -/

/-- Link between the ledger and the history of spends approved so far. -/
structure Tracks (lim : Limits) (l : Ledger) (hist : List Spend) : Prop where
  lifetime : l.lifetimeSpent = total hist
  window : ∀ now, l.lastBlock ≤ now →
    total (l.recent.filter (live lim now)) = total (hist.filter (live lim now))
  seen : ∀ s ∈ hist, s.block ≤ l.lastBlock

theorem Tracks.init (lim : Limits) : Tracks lim {} [] :=
  ⟨rfl, fun _ _ => rfl, fun _ h => by simp at h⟩

/-- Exactly when a request is approved, and what the ledger becomes. -/
theorem step_approved_iff {lim : Limits} {l : Ledger} {req : Request} {next : Ledger} :
    step lim l req = .approved next ↔
      (0 < req.amount ∧ l.lastBlock ≤ req.block ∧ req.amount ≤ lim.maxPerRequest ∧
        windowSpent lim l req.block + req.amount ≤ lim.maxPerWindow ∧
        l.lifetimeSpent + req.amount ≤ lim.maxLifetime) ∧
      next = { lastBlock := req.block
               recent := ⟨req.block, req.amount⟩ :: l.recent.filter (live lim req.block)
               lifetimeSpent := l.lifetimeSpent + req.amount } := by
  unfold step
  by_cases h0 : req.amount = 0
  · simp [h0]
  · by_cases hblk : req.block < l.lastBlock
    · simp [h0, hblk]
      omega
    · by_cases hreq : req.amount > lim.maxPerRequest
      · simp [h0, hblk, hreq]
        omega
      · by_cases hwin : windowSpent lim l req.block + req.amount > lim.maxPerWindow
        · simp [h0, hblk, hreq, hwin]
          omega
        · by_cases hlife : l.lifetimeSpent + req.amount > lim.maxLifetime
          · simp [h0, hblk, hreq, hwin, hlife]
            omega
          · simp [h0, hblk, hreq, hwin, hlife]
            constructor
            · intro h
              exact ⟨by omega, h.symm⟩
            · intro h
              exact h.2.symm

/-- A request inside every bound is always approved: the co-signer cannot stonewall. -/
theorem step_approves {lim : Limits} {l : Ledger} {req : Request}
    (hpos : 0 < req.amount) (hblk : l.lastBlock ≤ req.block)
    (hreq : req.amount ≤ lim.maxPerRequest)
    (hwin : windowSpent lim l req.block + req.amount ≤ lim.maxPerWindow)
    (hlife : l.lifetimeSpent + req.amount ≤ lim.maxLifetime) :
    ∃ next, step lim l req = .approved next :=
  ⟨_, step_approved_iff.mpr ⟨⟨hpos, hblk, hreq, hwin, hlife⟩, rfl⟩⟩

/-- One approval keeps the ledger tracking the history and keeps the history safe. -/
theorem step_approved_safe {lim : Limits} {l : Ledger} {req : Request} {next : Ledger}
    {hist : List Spend} (ht : Tracks lim l hist) (hs : Safe lim hist)
    (h : step lim l req = .approved next) :
    Tracks lim next (hist ++ [⟨req.block, req.amount⟩]) ∧
    Safe lim (hist ++ [⟨req.block, req.amount⟩]) := by
  obtain ⟨⟨hpos, hblk, hreq, hwin, hlife⟩, rfl⟩ := step_approved_iff.mp h
  have hwinHist : total (hist.filter (live lim req.block)) + req.amount ≤ lim.maxPerWindow := by
    rw [← ht.window req.block hblk]
    exact hwin
  refine ⟨⟨?_, ?_, ?_⟩, ⟨?_, ?_, ?_, ?_⟩⟩
  · simp [ht.lifetime]
  · intro now hnow
    have hnow' : req.block ≤ now := hnow
    have hold := ht.window now (Nat.le_trans hblk hnow')
    by_cases hl : live lim now ⟨req.block, req.amount⟩ = true
    · simp [List.filter_append, hl, filter_live_filter_live hnow', hold]
      omega
    · simp [List.filter_append, hl, filter_live_filter_live hnow', hold]
  · intro s hsMem
    simp only [List.mem_append, List.mem_singleton] at hsMem
    rcases hsMem with hsMem | rfl
    · exact Nat.le_trans (ht.seen s hsMem) hblk
    · exact Nat.le_refl _
  · intro s hsMem
    simp only [List.mem_append, List.mem_singleton] at hsMem
    rcases hsMem with hsMem | rfl
    · exact hs.perRequest s hsMem
    · exact ⟨hpos, hreq⟩
  · rw [List.pairwise_append]
    refine ⟨hs.monotone, by simp, ?_⟩
    intro a ha b hb
    simp only [List.mem_singleton] at hb
    subst hb
    exact Nat.le_trans (ht.seen a ha) hblk
  · intro h
    by_cases hc : covers lim h ⟨req.block, req.amount⟩ = true
    · have hle : req.block ≤ h := by
        simp [covers] at hc
        exact hc.1
      have hsub : total (hist.filter (covers lim h)) ≤ total (hist.filter (live lim req.block)) :=
        total_filter_le_of_imp hist (fun s hcs => by
          simp [covers] at hcs
          exact live_of_le hle hcs.2)
      simp [List.filter_append, hc]
      omega
    · have := hs.window h
      simp [List.filter_append, hc]
      exact this
  · simp
    have := ht.lifetime
    omega

theorem approvals_safe_from {lim : Limits} (reqs : List Request) {l : Ledger} {hist : List Spend}
    (ht : Tracks lim l hist) (hs : Safe lim hist) :
    Safe lim (hist ++ approvals lim l reqs) := by
  induction reqs generalizing l hist with
  | nil => simpa [approvals] using hs
  | cons req rest ih =>
    unfold approvals
    cases h : step lim l req with
    | refused _ => exact ih ht hs
    | approved next =>
      obtain ⟨ht', hs'⟩ := step_approved_safe ht hs h
      have := ih ht' hs'
      simpa using this

-- #region run_theorem
/-- No finite sequence of requests, valid, malicious, or reordered, can make the co-signer
approve spends that break `Safe`. -/
theorem approvals_safe (lim : Limits) (reqs : List Request) :
    Safe lim (approvals lim {} reqs) := by
  have h := approvals_safe_from reqs (Tracks.init lim)
    ⟨fun _ h => by simp at h, List.Pairwise.nil, fun _ => Nat.zero_le _, Nat.zero_le _⟩
  simpa using h
-- #endregion run_theorem

/-- A refusal never changes the ledger. -/
theorem apply_refused {lim : Limits} {l : Ledger} {req : Request} {why : Refusal}
    (h : step lim l req = .refused why) : apply lim l req = l := by
  simp [apply, h]

end Vouch
