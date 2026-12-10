import VouchSecrecy.Audit

/-! # VouchSecrecy.Workbench: Verified UI truthfulness for the developer workbench

When a developer GUI combines source-level coverage and Cognitive CRAP (`leancov`) with post-link
binary secrecy (`Lean -> C -> Asm -> Lean`) and hardware timing telemetry (`dudect`), the view
itself can satisfy a `LeanNative.Spec`-style invariant: a green `positive` badge is rendered if and
only if every underlying static, coverage, and negative-control obligation passed. -/

namespace VouchSecrecy

-- #region workbench_spec
/-- Semantic badge tone rendered in a `LeanNative` developer workbench row. -/
inductive BadgeTone where
  | positive
  | warning
  | negative
  deriving Repr, DecidableEq

/-- Unified audit record for one compiled declaration in the workbench. -/
structure SymbolReport where
  name : String
  isSecret : Bool
  secrecy : Verdict
  negativeControlsTripped : Bool
  dudectMaxAbsT_x100 : Nat
  branchCoveragePct : Nat
  cognitiveCrap_x10 : Nat
  survivingMutants : Nat
  deriving Repr, DecidableEq

/-- Compute the badge tone shown in the sidebar and toolbar for `r`. -/
def renderBadgeTone (r : SymbolReport) : BadgeTone :=
  if r.isSecret then
    match r.secrecy with
    | .failed _ => .negative
    | .clean =>
      if !r.negativeControlsTripped || r.dudectMaxAbsT_x100 >= 450 then
        .negative
      else if r.branchCoveragePct < 100 || r.survivingMutants > 0 || r.cognitiveCrap_x10 > 150 then
        .warning
      else
        .positive
  else if r.branchCoveragePct < 100 || r.survivingMutants > 0 || r.cognitiveCrap_x10 > 150 then
    .warning
  else
    .positive

/-- UI truthfulness theorem: a `@[secret]` declaration can never display a `.positive` (green)
badge unless its lifted binary passed `.clean`, mandatory negative controls tripped, empirical
`|t| < 4.50`, branch coverage is `100%`, zero mutants survived, and Cognitive CRAP is at most `15.0`. -/
theorem secret_badge_positive_iff (r : SymbolReport) (hsec : r.isSecret = true) :
    renderBadgeTone r = .positive ↔
      r.secrecy = .clean ∧
      r.negativeControlsTripped = true ∧
      r.dudectMaxAbsT_x100 < 450 ∧
      100 ≤ r.branchCoveragePct ∧
      r.survivingMutants = 0 ∧
      r.cognitiveCrap_x10 ≤ 150 := by
  unfold renderBadgeTone
  simp only [hsec, ↓reduceIte]
  cases h : r.secrecy with
  | failed v => simp
  | clean =>
    dsimp only
    split
    · rename_i hbad
      simp only [reduceCtorEq, false_iff, true_and, not_and]
      intro hnc ht _ _ _
      simp [hnc, Nat.not_le.mpr ht] at hbad
    · rename_i hok
      have ⟨hnc, ht⟩ : r.negativeControlsTripped = true ∧ r.dudectMaxAbsT_x100 < 450 := by
        cases hn : r.negativeControlsTripped
        · simp [hn] at hok
        · simp [hn] at hok
          exact ⟨rfl, hok⟩
      split
      · rename_i hwarn
        simp only [reduceCtorEq, false_iff]
        rintro ⟨_, _, _, hcov, hmut, hcrap⟩
        have h1 : ¬(r.branchCoveragePct < 100) := by omega
        have h2 : ¬(r.survivingMutants > 0) := by omega
        have h3 : ¬(r.cognitiveCrap_x10 > 150) := by omega
        simp [h1, h2, h3] at hwarn
      · rename_i hgood
        simp only [true_iff, true_and]
        simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hgood
        obtain ⟨⟨h1, h2⟩, h3⟩ := hgood
        exact ⟨hnc, ht, by omega, by omega, by omega⟩
-- #endregion workbench_spec

end VouchSecrecy
