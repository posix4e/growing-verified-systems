/-! # VouchSecrecy.Audit: Lifted machine-code taint, stack-residue, and DSE zeroization audit

Models the post-link `Lean -> C -> Asm -> Lean` binary secrecy check over lifted machine micro-ops:
tracking register taint, `%rsp`-relative stack spills, and heap zero-stores across optimization,
along with a soundness theorem (`audit_clean_noninterference`) and mandatory positive and negative
controls. -/

namespace VouchSecrecy

-- #region taint_model
/-- Two-point secrecy lattice: public values vs. secret-derived values. -/
inductive Taint where
  | pub
  | sec
  deriving Repr, DecidableEq, Inhabited

def Taint.join : Taint → Taint → Taint
  | .pub, .pub => .pub
  | _, _ => .sec

/-- Small register, stack-slot, and heap-cell indices representing lifted machine state. -/
abbrev Reg := Fin 4
abbrev Slot := Fin 4
abbrev Cell := Fin 2

/-- Lifted machine micro-operations capturing timing, memory, stack-spill, and DSE wipe hazards. -/
inductive MicroOp where
  | movImm (dst : Reg) (val : UInt64)
  | binOp (dst lhs rhs : Reg)
  | cmov (cond : Reg) (dst src : Reg)
  | branchIfZero (cond : Reg) (label : Nat)
  | loadAddr (dst addrReg : Reg)
  | varDiv (dst num den : Reg)
  | spillStack (slot : Slot) (src : Reg)
  | reloadStack (dst : Reg) (slot : Slot)
  | scrubStack (slot : Slot)
  | storeHeap (cell : Cell) (src : Reg)
  | wipeHeapExplicit (cell : Cell)
  | wipeHeapNaiveDse (cell : Cell)
  | freeHeap (cell : Cell)
  deriving Repr, DecidableEq
-- #endregion taint_model

/-- Concrete machine state for operational semantics and non-interference proofs. -/
structure MachineState where
  regs : Reg → UInt64
  mem : UInt64 → UInt64
  stack : Slot → UInt64
  heap : Cell → UInt64
  deriving Inhabited

/-- Observable side-channel event emitted during execution (branch decisions, memory addresses,
variable-time divider operands). -/
inductive ObsEvent where
  | branch (label : Nat) (taken : Bool)
  | memAddr (addr : UInt64)
  | divOperands (num den : UInt64)
  deriving Repr, DecidableEq

private def updateFn {α β : Type} [DecidableEq α] (f : α → β) (k : α) (v : β) : α → β :=
  fun x => if x = k then v else f x

/-- Execute one micro-op; note that `wipeHeapNaiveDse` followed by `freeHeap` represents a dead
store eliminated by `-O3` before `free` (leaving the prior secret payload intact in freed memory). -/
def stepOp (s : MachineState) : MicroOp → MachineState × Option ObsEvent
  | .movImm dst val =>
    ({ s with regs := updateFn s.regs dst val }, none)
  | .binOp dst lhs rhs =>
    ({ s with regs := updateFn s.regs dst (s.regs lhs ^^^ s.regs rhs) }, none)
  | .cmov cond dst src =>
    let picked := if s.regs cond == 0 then s.regs dst else s.regs src
    ({ s with regs := updateFn s.regs dst picked }, none)
  | .branchIfZero cond label =>
    (s, some (.branch label (s.regs cond == 0)))
  | .loadAddr dst addrReg =>
    let addr := s.regs addrReg
    ({ s with regs := updateFn s.regs dst (s.mem addr) }, some (.memAddr addr))
  | .varDiv dst num den =>
    let q := if s.regs den == 0 then 0 else s.regs num / s.regs den
    ({ s with regs := updateFn s.regs dst q }, some (.divOperands (s.regs num) (s.regs den)))
  | .spillStack slot src =>
    ({ s with stack := updateFn s.stack slot (s.regs src) }, none)
  | .reloadStack dst slot =>
    ({ s with regs := updateFn s.regs dst (s.stack slot) }, none)
  | .scrubStack slot =>
    ({ s with stack := updateFn s.stack slot 0 }, none)
  | .storeHeap cell src =>
    ({ s with heap := updateFn s.heap cell (s.regs src) }, none)
  | .wipeHeapExplicit cell =>
    ({ s with heap := updateFn s.heap cell 0 }, none)
  | .wipeHeapNaiveDse _ =>
    (s, none)
  | .freeHeap _ =>
    (s, none)

def execProg : List MicroOp → MachineState → MachineState × List ObsEvent
  | [], s => (s, [])
  | op :: rest, s =>
    let (s', ev) := stepOp s op
    let (sFinal, evs) := execProg rest s'
    match ev with
    | some e => (sFinal, e :: evs)
    | none => (sFinal, evs)

-- #region audit_fn
/-- Why a lifted machine function failed the binary secrecy and zeroization audit. -/
inductive Violation where
  | branchLeak (label : Nat) (reg : Reg)
  | addrLeak (reg : Reg)
  | varTimeDiv (num den : Reg)
  | unwipedHeapAtFree (cell : Cell)
  | unwipedStackAtRet (slot : Slot)
  deriving Repr, DecidableEq

/-- Result of auditing a lifted machine function. -/
inductive Verdict where
  | clean
  | failed (reason : Violation)
  deriving Repr, DecidableEq

/-- Abstract secrecy state tracked per instruction across registers, stack slots, and heap cells. -/
structure AbsState where
  regs : Reg → Taint
  stack : Slot → Taint
  heap : Cell → Taint

def stepAbs (a : AbsState) : MicroOp → Except Violation AbsState
  | .movImm dst _ =>
    .ok { a with regs := updateFn a.regs dst .pub }
  | .binOp dst lhs rhs =>
    .ok { a with regs := updateFn a.regs dst (Taint.join (a.regs lhs) (a.regs rhs)) }
  | .cmov cond dst src =>
    let joined := Taint.join (a.regs cond) (Taint.join (a.regs dst) (a.regs src))
    .ok { a with regs := updateFn a.regs dst joined }
  | .branchIfZero cond label =>
    if a.regs cond == .sec then .error (.branchLeak label cond) else .ok a
  | .loadAddr dst addrReg =>
    if a.regs addrReg == .sec then
      .error (.addrLeak addrReg)
    else
      .ok { a with regs := updateFn a.regs dst .pub }
  | .varDiv dst num den =>
    if a.regs num == .sec || a.regs den == .sec then
      .error (.varTimeDiv num den)
    else
      .ok { a with regs := updateFn a.regs dst .pub }
  | .spillStack slot src =>
    .ok { a with stack := updateFn a.stack slot (a.regs src) }
  | .reloadStack dst slot =>
    .ok { a with regs := updateFn a.regs dst (a.stack slot) }
  | .scrubStack slot =>
    .ok { a with stack := updateFn a.stack slot .pub }
  | .storeHeap cell src =>
    .ok { a with heap := updateFn a.heap cell (a.regs src) }
  | .wipeHeapExplicit cell =>
    .ok { a with heap := updateFn a.heap cell .pub }
  | .wipeHeapNaiveDse _ =>
    .ok a
  | .freeHeap cell =>
    if a.heap cell == .sec then .error (.unwipedHeapAtFree cell) else .ok a

def runAbs : List MicroOp → AbsState → Except Violation AbsState
  | [], a => .ok a
  | op :: rest, a => do
    let a' ← stepAbs a op
    runAbs rest a'

def firstUnwipedSlot (stack : Slot → Taint) : Option Slot :=
  ([⟨0, by decide⟩, ⟨1, by decide⟩, ⟨2, by decide⟩, ⟨3, by decide⟩] : List Slot).find?
    fun sl => stack sl == .sec

/-- Audit `prog` starting with `secretRegs` marked `.sec` and stack/heap initially `.pub`. -/
def audit (prog : List MicroOp) (secretRegs : List Reg) : Verdict :=
  let init : AbsState :=
    { regs := fun r => if secretRegs.contains r then .sec else .pub
      stack := fun _ => .pub
      heap := fun _ => .pub }
  match runAbs prog init with
  | .error v => .failed v
  | .ok final =>
    match firstUnwipedSlot final.stack with
    | some sl => .failed (.unwipedStackAtRet sl)
    | none => .clean
-- #endregion audit_fn

/-- Two concrete machine states agree on every component marked `.pub` by `a`, as well as public memory. -/
structure LowEquiv (a : AbsState) (s₁ s₂ : MachineState) : Prop where
  regs : ∀ r, a.regs r = .pub → s₁.regs r = s₂.regs r
  mem : s₁.mem = s₂.mem
  stack : ∀ sl, a.stack sl = .pub → s₁.stack sl = s₂.stack sl
  heap : ∀ c, a.heap c = .pub → s₁.heap c = s₂.heap c

private theorem join_eq_pub_iff {t₁ t₂ : Taint} :
    Taint.join t₁ t₂ = .pub ↔ t₁ = .pub ∧ t₂ = .pub := by
  cases t₁ <;> cases t₂ <;> simp [Taint.join]

private theorem stepAbs_sound {a a' : AbsState} {op : MicroOp} {s₁ s₂ : MachineState}
    (hstep : stepAbs a op = .ok a') (heq : LowEquiv a s₁ s₂) :
    LowEquiv a' (stepOp s₁ op).1 (stepOp s₂ op).1 ∧ (stepOp s₁ op).2 = (stepOp s₂ op).2 := by
  cases op with
  | movImm dst val =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, rfl⟩
    intro r hr
    by_cases h : r = dst
    · simp [stepOp, updateFn, h]
    · simp [stepOp, updateFn, h] at hr ⊢
      exact heq.regs r hr
  | binOp dst lhs rhs =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, rfl⟩
    intro r hr
    by_cases h : r = dst
    · subst h
      simp [updateFn] at hr
      obtain ⟨hl, hrhs⟩ := join_eq_pub_iff.mp hr
      simp [stepOp, updateFn, heq.regs lhs hl, heq.regs rhs hrhs]
    · simp [stepOp, updateFn, h] at hr ⊢
      exact heq.regs r hr
  | cmov cond dst src =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, rfl⟩
    intro r hr
    by_cases h : r = dst
    · subst h
      simp [updateFn] at hr
      obtain ⟨hc, hrest⟩ := join_eq_pub_iff.mp hr
      obtain ⟨hd, hs⟩ := join_eq_pub_iff.mp hrest
      simp [stepOp, updateFn, heq.regs cond hc, heq.regs r hd, heq.regs src hs]
    · simp [stepOp, updateFn, h] at hr ⊢
      exact heq.regs r hr
  | branchIfZero cond label =>
    cases hc : a.regs cond
    · simp [stepAbs, hc] at hstep
      subst hstep
      exact ⟨heq, by simp [stepOp, heq.regs cond hc]⟩
    · simp [stepAbs, hc] at hstep
  | loadAddr dst addrReg =>
    cases hc : a.regs addrReg
    · simp [stepAbs, hc] at hstep
      subst hstep
      have haddrEq : s₁.regs addrReg = s₂.regs addrReg := heq.regs addrReg hc
      refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, by simp [stepOp, haddrEq]⟩
      intro r hr
      by_cases h : r = dst
      · subst h
        simp [stepOp, updateFn, haddrEq, heq.mem]
      · simp [stepOp, updateFn, h] at hr ⊢
        exact heq.regs r hr
    · simp [stepAbs, hc] at hstep
  | varDiv dst num den =>
    cases hnum : a.regs num <;> cases hden : a.regs den
    · simp [stepAbs, hnum, hden] at hstep
      subst hstep
      have hnEq := heq.regs num hnum
      have hdEq := heq.regs den hden
      refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, by simp [stepOp, hnEq, hdEq]⟩
      intro r hr
      by_cases h : r = dst
      · subst h
        simp [stepOp, updateFn, hnEq, hdEq]
      · simp [stepOp, updateFn, h] at hr ⊢
        exact heq.regs r hr
    · simp [stepAbs, hnum, hden] at hstep
    · simp [stepAbs, hnum, hden] at hstep
    · simp [stepAbs, hnum, hden] at hstep
  | spillStack slot src =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨heq.regs, heq.mem, ?_, heq.heap⟩, rfl⟩
    intro sl hsl
    by_cases h : sl = slot
    · subst h
      simp [updateFn] at hsl
      simp [stepOp, updateFn, heq.regs src hsl]
    · simp [stepOp, updateFn, h] at hsl ⊢
      exact heq.stack sl hsl
  | reloadStack dst slot =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨?_, heq.mem, heq.stack, heq.heap⟩, rfl⟩
    intro r hr
    by_cases h : r = dst
    · subst h
      simp [updateFn] at hr
      simp [stepOp, updateFn, heq.stack slot hr]
    · simp [stepOp, updateFn, h] at hr ⊢
      exact heq.regs r hr
  | scrubStack slot =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨heq.regs, heq.mem, ?_, heq.heap⟩, rfl⟩
    intro sl hsl
    by_cases h : sl = slot
    · simp [stepOp, updateFn, h]
    · simp [stepOp, updateFn, h] at hsl ⊢
      exact heq.stack sl hsl
  | storeHeap cell src =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨heq.regs, heq.mem, heq.stack, ?_⟩, rfl⟩
    intro c hc
    by_cases h : c = cell
    · subst h
      simp [updateFn] at hc
      simp [stepOp, updateFn, heq.regs src hc]
    · simp [stepOp, updateFn, h] at hc ⊢
      exact heq.heap c hc
  | wipeHeapExplicit cell =>
    simp [stepAbs] at hstep
    subst hstep
    refine ⟨⟨heq.regs, heq.mem, heq.stack, ?_⟩, rfl⟩
    intro c hc
    by_cases h : c = cell
    · simp [stepOp, updateFn, h]
    · simp [stepOp, updateFn, h] at hc ⊢
      exact heq.heap c hc
  | wipeHeapNaiveDse _ =>
    simp [stepAbs] at hstep
    subst hstep
    exact ⟨heq, rfl⟩
  | freeHeap cell =>
    cases hc : a.heap cell
    · simp [stepAbs, hc] at hstep
      subst hstep
      exact ⟨heq, rfl⟩
    · simp [stepAbs, hc] at hstep

private theorem runAbs_sound {prog : List MicroOp} {a a' : AbsState} {s₁ s₂ : MachineState}
    (hrun : runAbs prog a = .ok a') (heq : LowEquiv a s₁ s₂) :
    LowEquiv a' (execProg prog s₁).1 (execProg prog s₂).1 ∧
      (execProg prog s₁).2 = (execProg prog s₂).2 := by
  induction prog generalizing a s₁ s₂ with
  | nil =>
    simp [runAbs] at hrun
    subst hrun
    exact ⟨heq, rfl⟩
  | cons op rest ih =>
    simp [runAbs, Bind.bind, Except.bind] at hrun
    split at hrun
    · contradiction
    · rename_i aMid hstep
      obtain ⟨heqMid, hev⟩ := stepAbs_sound hstep heq
      obtain ⟨heqFin, hevs⟩ := ih hrun heqMid
      simp only [execProg]
      rw [← hev]
      cases h : (stepOp s₁ op).2 <;> simp [hevs, heqFin]

private theorem all_slots_pub_of_find_none {stack : Slot → Taint}
    (h : firstUnwipedSlot stack = none) (sl : Slot) : stack sl = .pub := by
  unfold firstUnwipedSlot at h
  rw [List.find?_eq_none] at h
  have hmem : sl ∈ ([⟨0, by decide⟩, ⟨1, by decide⟩, ⟨2, by decide⟩, ⟨3, by decide⟩] : List Slot) := by
    rcases sl with ⟨n, hn⟩
    have : n = 0 ∨ n = 1 ∨ n = 2 ∨ n = 3 := by omega
    rcases this with rfl | rfl | rfl | rfl <;> simp
  have hne : ¬(stack sl == .sec) = true := h sl hmem
  cases hs : stack sl <;> simp [hs] at hne <;> rfl

-- #region noninterference
/-- Soundness of the binary secrecy and stack-residue checker: if `audit prog secretRegs = .clean`,
then for any two initial states agreeing on public registers, memory, stack, and heap (while
differing arbitrarily on `secretRegs`), executing `prog` emits the **exact same observable
branch/address/division trace** and leaves **every stack slot independent of the secret inputs**. -/
theorem audit_clean_noninterference
    (prog : List MicroOp) (secretRegs : List Reg) (s₁ s₂ : MachineState)
    (haudit : audit prog secretRegs = .clean)
    (hregs : ∀ r, r ∉ secretRegs → s₁.regs r = s₂.regs r)
    (hmem : s₁.mem = s₂.mem)
    (hstack : s₁.stack = s₂.stack)
    (hheap : s₁.heap = s₂.heap) :
    (execProg prog s₁).2 = (execProg prog s₂).2 ∧
      ∀ sl : Slot, (execProg prog s₁).1.stack sl = (execProg prog s₂).1.stack sl := by
  dsimp only [audit] at haudit
  split at haudit
  · contradiction
  · rename_i final hrun
    split at haudit
    · contradiction
    · rename_i hslots
      have hinit : LowEquiv
          { regs := fun r => if secretRegs.contains r then .sec else .pub
            stack := fun _ => .pub
            heap := fun _ => .pub } s₁ s₂ := by
        refine ⟨?_, hmem, fun sl _ => congrFun hstack sl, fun c _ => congrFun hheap c⟩
        intro r hr
        have hnot : r ∉ secretRegs := by
          intro hin
          have hc : secretRegs.contains r = true := List.contains_iff_mem.mpr hin
          have hr' : (if secretRegs.contains r = true then Taint.sec else Taint.pub) = Taint.pub := hr
          rw [hc] at hr'
          contradiction
        exact hregs r hnot
      obtain ⟨hfin, htrace⟩ := runAbs_sound hrun hinit
      refine ⟨htrace, fun sl => hfin.stack sl (all_slots_pub_of_find_none hslots sl)⟩
-- #endregion noninterference

-- #region negative_controls
/-- Hardened `@[secret]` lifted trace: branchless XOR, explicit stack scrub, and DSE-proof
`wipeHeapExplicit` before `freeHeap`. -/
def hardenedProg : List MicroOp :=
  [ .binOp 2 0 1
  , .spillStack 0 2
  , .reloadStack 3 0
  , .scrubStack 0
  , .storeHeap 0 3
  , .wipeHeapExplicit 0
  , .freeHeap 0 ]

/-- Negative control 1 (`Fe.same`): branches on a secret XOR result (`cmpq` + `jne`). -/
def branchLeakProg : List MicroOp :=
  [ .binOp 2 0 1
  , .branchIfZero 2 1 ]

/-- Negative control 2 (baseline `Fe.add` cold allocator path): spills a secret limb to stack slot 0
and returns without scrubbing the frame. -/
def unwipedSpillProg : List MicroOp :=
  [ .spillStack 0 0
  , .reloadStack 2 0 ]

/-- Negative control 3 (Clang `-O3` DSE): calls naive `memset` right before `free`, which LLVM
deletes as a dead store. -/
def dseDeletedWipeProg : List MicroOp :=
  [ .storeHeap 0 0
  , .wipeHeapNaiveDse 0
  , .freeHeap 0 ]

theorem hardenedProg_clean : audit hardenedProg [0, 1] = .clean := rfl

theorem branchLeakProg_caught :
    audit branchLeakProg [0, 1] = .failed (.branchLeak 1 2) := rfl

theorem unwipedSpillProg_caught :
    audit unwipedSpillProg [0] = .failed (.unwipedStackAtRet 0) := rfl

theorem dseDeletedWipeProg_caught :
    audit dseDeletedWipeProg [0] = .failed (.unwipedHeapAtFree 0) := rfl
-- #endregion negative_controls

end VouchSecrecy
