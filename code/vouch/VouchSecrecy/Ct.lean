/-! # VouchSecrecy.Ct: Branchless word operations versus short-circuiting equality

In Lean's logic, `naiveSame4` and `ctEq4` are the exact same boolean function (`naiveSame4_eq_ctEq4`).
In compiled x86-64 or ARM64 machine code, `naiveSame4` emits three conditional jumps that exit on
the first mismatching limb, while `ctEq4` folds all four 64-bit words with bitwise XOR and OR. -/

namespace VouchSecrecy

-- #region ct_words
/-- Four 64-bit limbs holding a 256-bit secret scalar, nonce, or field element. -/
structure Limb4 where
  w0 : UInt64
  w1 : UInt64
  w2 : UInt64
  w3 : UInt64
  deriving Repr, DecidableEq, Inhabited

/-- All-ones mask (`0xffff_ffff_ffff_ffff`) when `c = true`, all-zeros (`0`) when `c = false`. -/
def ctMask64 (c : Bool) : UInt64 :=
  0 - c.toUInt64

/-- Branchless word select: picks `onTrue` when `c = true` and `onFalse` when `c = false`. -/
def ctSelect64 (c : Bool) (onTrue onFalse : UInt64) : UInt64 :=
  let m := ctMask64 c
  (onTrue &&& m) ||| (onFalse &&& (~~~m))

/-- Branchless zero check using the top bit of `x ||| (0 - x)`. -/
def ctIsZero64 (x : UInt64) : Bool :=
  (((x ||| (0 - x)) >>> 63) ^^^ 1) == 1

/-- Constant-time 256-bit equality: accumulates differences across every limb before testing zero. -/
def ctEq4 (a b : Limb4) : Bool :=
  let diff := (a.w0 ^^^ b.w0) ||| (a.w1 ^^^ b.w1) ||| (a.w2 ^^^ b.w2) ||| (a.w3 ^^^ b.w3)
  ctIsZero64 diff

/-- Branchless 256-bit conditional selection across all four limbs. -/
def ctChoose4 (c : Bool) (onTrue onFalse : Limb4) : Limb4 :=
  { w0 := ctSelect64 c onTrue.w0 onFalse.w0
    w1 := ctSelect64 c onTrue.w1 onFalse.w1
    w2 := ctSelect64 c onTrue.w2 onFalse.w2
    w3 := ctSelect64 c onTrue.w3 onFalse.w3 }

/-- Ordinary structural equality: short-circuits on the first mismatching 64-bit limb. -/
def naiveSame4 (a b : Limb4) : Bool :=
  a.w0 == b.w0 && a.w1 == b.w1 && a.w2 == b.w2 && a.w3 == b.w3
-- #endregion ct_words

private theorem bitvec64_and_allOnes (v : BitVec 64) :
    v &&& 18446744073709551615#64 = v := by
  ext i hi
  have h1 : (18446744073709551615#64).getLsbD i = true := by
    revert i
    decide
  rw [← BitVec.getLsbD_eq_getElem, ← BitVec.getLsbD_eq_getElem]
  simp [h1]

private theorem ctSelect64_true (a b : UInt64) : ctSelect64 true a b = a := by
  apply UInt64.eq_of_toBitVec_eq
  have hm : (ctMask64 true).toBitVec = 18446744073709551615#64 := by decide
  have hnm : (~~~ctMask64 true).toBitVec = 0#64 := by decide
  simp [ctSelect64, UInt64.toBitVec_or, UInt64.toBitVec_and, hm, hnm, bitvec64_and_allOnes]

private theorem ctSelect64_false (a b : UInt64) : ctSelect64 false a b = b := by
  apply UInt64.eq_of_toBitVec_eq
  have hm : (ctMask64 false).toBitVec = 0#64 := by decide
  have hnm : (~~~ctMask64 false).toBitVec = 18446744073709551615#64 := by decide
  simp [ctSelect64, UInt64.toBitVec_or, UInt64.toBitVec_and, hm, hnm, bitvec64_and_allOnes]

private theorem uint64_or_eq_zero {x y : UInt64} :
    x ||| y = 0 ↔ x = 0 ∧ y = 0 := by
  constructor
  · intro h
    have hbv : (x ||| y).toBitVec = 0#64 := congrArg UInt64.toBitVec h
    rw [UInt64.toBitVec_or] at hbv
    constructor <;> apply UInt64.eq_of_toBitVec_eq <;> ext i hi <;>
      rw [← BitVec.getLsbD_eq_getElem, ← BitVec.getLsbD_eq_getElem]
    · have hi' := congrArg (fun v => v.getLsbD i) hbv
      simp at hi'
      simpa using hi'.1
    · have hi' := congrArg (fun v => v.getLsbD i) hbv
      simp at hi'
      simpa using hi'.2
  · rintro ⟨rfl, rfl⟩
    decide

private theorem uint64_xor_eq_zero {x y : UInt64} :
    x ^^^ y = 0 ↔ x = y := by
  constructor
  · intro h
    apply UInt64.eq_of_toBitVec_eq
    have hbv : (x ^^^ y).toBitVec = 0#64 := congrArg UInt64.toBitVec h
    rw [UInt64.toBitVec_xor] at hbv
    ext i hi
    rw [← BitVec.getLsbD_eq_getElem, ← BitVec.getLsbD_eq_getElem]
    have hi' := congrArg (fun v => v.getLsbD i) hbv
    simp at hi'
    exact hi'
  · rintro rfl
    apply UInt64.eq_of_toBitVec_eq
    simp

private theorem ctIsZero64_eq_beq_zero (x : UInt64) :
    ctIsZero64 x = (x == 0) := by
  by_cases hx : x = 0
  · subst hx
    decide
  · have hbeq : (x == 0) = false := beq_false_of_ne hx
    rw [hbeq]
    unfold ctIsZero64
    have hmsb : ((x ||| (0 - x)) >>> 63) = 1 := by
      have hpos : 0 < x.toBitVec.toNat := by
        have hne : x.toBitVec ≠ 0#64 := fun h => hx (UInt64.eq_of_toBitVec_eq h)
        exact Nat.pos_of_ne_zero fun hz => hne (BitVec.eq_of_toNat_eq hz)
      have hlt : x.toBitVec.toNat < 2 ^ 64 := x.toBitVec.isLt
      have htop : (x ||| (0 - x)).toBitVec.getLsbD 63 = true := by
        rw [UInt64.toBitVec_or, UInt64.toBitVec_sub, BitVec.getLsbD_or, Bool.or_eq_true]
        by_cases hhi : x.toBitVec.toNat ≥ 2 ^ 63
        · left
          have hdiv : x.toBitVec.toNat / 2 ^ 63 = 1 := by omega
          simp only [BitVec.getLsbD, Nat.testBit, Nat.shiftRight_eq_div_pow, hdiv]
          decide
        · right
          have hneg : ((0 : UInt64).toBitVec - x.toBitVec).toNat = 2 ^ 64 - x.toBitVec.toNat := by
            rw [BitVec.toNat_sub]
            have hz : (0 : UInt64).toBitVec.toNat = 0 := rfl
            rw [hz]
            omega
          have hdiv : ((0 : UInt64).toBitVec - x.toBitVec).toNat / 2 ^ 63 = 1 := by omega
          simp only [BitVec.getLsbD, Nat.testBit, Nat.shiftRight_eq_div_pow, hdiv]
          decide
      have hge : 2 ^ 63 ≤ (x ||| (0 - x)).toNat := by
        have htb : (x ||| (0 - x)).toBitVec.toNat.testBit 63 = true := by
          simpa [BitVec.getLsbD] using htop
        exact Nat.ge_two_pow_of_testBit htb
      have hltOr : (x ||| (0 - x)).toNat < 2 ^ 64 := (x ||| (0 - x)).toBitVec.isLt
      apply UInt64.eq_of_toBitVec_eq
      apply BitVec.eq_of_toNat_eq
      change ((x ||| (0 - x)) >>> 63).toNat = 1
      rw [UInt64.toNat_shiftRight]
      have hmod : (63 : UInt64).toNat % 64 = 63 := by decide
      rw [hmod, Nat.shiftRight_eq_div_pow]
      omega
    rw [hmsb]
    decide

-- #region ct_equiv
/-- Branchless `ctSelect64` computes the exact same word as `if c then onTrue else onFalse`. -/
theorem ctSelect64_spec (c : Bool) (onTrue onFalse : UInt64) :
    ctSelect64 c onTrue onFalse = if c then onTrue else onFalse := by
  cases c
  · exact ctSelect64_false onTrue onFalse
  · exact ctSelect64_true onTrue onFalse

/-- Branchless `ctChoose4` matches `if c then onTrue else onFalse` on every 256-bit value. -/
theorem ctChoose4_spec (c : Bool) (onTrue onFalse : Limb4) :
    ctChoose4 c onTrue onFalse = if c then onTrue else onFalse := by
  cases c <;> simp [ctChoose4, ctSelect64_spec]

/-- `ctEq4` and short-circuiting `naiveSame4` return the exact same `Bool` on every input—proving
that functional equivalence alone cannot distinguish constant-time code from a timing leak. -/
theorem naiveSame4_eq_ctEq4 (a b : Limb4) :
    naiveSame4 a b = ctEq4 a b := by
  unfold naiveSame4 ctEq4
  rw [ctIsZero64_eq_beq_zero]
  by_cases h : (a.w0 == b.w0 && a.w1 == b.w1 && a.w2 == b.w2 && a.w3 == b.w3) = true
  · rw [h]
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    rcases h with ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩
    symm
    rw [beq_iff_eq, uint64_or_eq_zero, uint64_or_eq_zero, uint64_or_eq_zero,
        uint64_xor_eq_zero, uint64_xor_eq_zero, uint64_xor_eq_zero, uint64_xor_eq_zero]
    exact ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩
  · have hfalse : (a.w0 == b.w0 && a.w1 == b.w1 && a.w2 == b.w2 && a.w3 == b.w3) = false :=
      Bool.eq_false_iff.mpr h
    rw [hfalse]
    symm
    rw [beq_eq_false_iff_ne]
    intro hz
    rw [uint64_or_eq_zero, uint64_or_eq_zero, uint64_or_eq_zero,
        uint64_xor_eq_zero, uint64_xor_eq_zero, uint64_xor_eq_zero, uint64_xor_eq_zero] at hz
    rcases hz with ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩
    apply h
    simp [h0, h1, h2, h3]

/-- `ctEq4 a b` returns `true` if and only if `a = b`. -/
theorem ctEq4_iff_eq (a b : Limb4) :
    ctEq4 a b = true ↔ a = b := by
  rw [← naiveSame4_eq_ctEq4]
  cases a with | mk a0 a1 a2 a3 =>
  cases b with | mk b0 b1 b2 b3 =>
  simp only [naiveSame4, Bool.and_eq_true, beq_iff_eq, Limb4.mk.injEq]
  exact ⟨fun ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩ => ⟨h0, h1, h2, h3⟩,
         fun ⟨h0, h1, h2, h3⟩ => ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩⟩
-- #endregion ct_equiv

end VouchSecrecy
