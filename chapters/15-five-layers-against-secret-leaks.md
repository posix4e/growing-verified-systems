# Chapter 15: Five Layers Against Secret Leaks

In Chapter 14, we replaced Vouch's HMAC stub with a constant-time signer written on fixed-width 64-bit machine words (`Ct`), proved it functionally equal to a textbook mathematical specification (`Spec`), and deleted the unproved fast path.

If we stopped there and declared the signer "formally verified," we would be lying to ourselves and to our users.

A proof in Lean's kernel talks about mathematical functions on values. An attacker never interacts with a mathematical function. An attacker measures how many nanoseconds a signing request takes over `vsock`, watches which cache lines get evicted on a shared core, or reads leftover stack frames and freed allocator slabs after an enclave crash or memory-disclosure bug. Between the Lean definition our theorem mentions and the silicon that actually runs sit Lean's LCNF compiler passes, its reference-counting and object-reuse pass (`ExpandResetReuse`), its C emitter (`EmitC`), a thousand lines of inline runtime helpers in `lean.h`, Clang `-O3`, and the platform linker. None of those layers care about our equivalence proof, and every single one of them will happily trade secret hygiene for speed unless it is pinned down and checked.

Early on, when I built `silo-os` and the first constant-time curve code for Winnow (`SecpCt`), we defended against timing leaks with three layers:

1. **A proof of functional equivalence (`Ct = Spec`)**, showing the branchless arithmetic computes the right answer on every input.
2. **A static secret-taint check (`Mini/Constant.lean`)** on the tiny runtime helpers (`silo_secret_equal`, `silo_secret_select`) written in `Mini/` before printing C, paired with turning on Intel's Data Operand Independent Timing Mode (`DOITM`) in `boot/early.c`.
3. **A compiled-binary check under Valgrind (`CtCheck`)** marking private keys and nonces undefined, paired with an intentional `ct-check-min leak` subcommand that *must* fail with exit code 9 so CI knows Valgrind is awake.

Those three layers caught real bugs, and they still left an uncomfortable blind spot right in the middle: the elliptic-curve and scalar arithmetic itself was ordinary Lean 4 held to human discipline in the source. We kept secrets in `UInt64` limbs rather than variable-length `Nat`s, replaced `if` with bitwise masks, and hoped neither Lean's runtime nor Clang `-O3` undid that discipline downstream.

Then we ran an experiment inspired by the old Google Translate parlor trick—where you translate a paragraph from English into Japanese and back into English three times to watch what mutates and what reaches a fixed point. We took 17 functions from `SecpCt`, compiled them through `Lean -> C -> x86-64 / ARM64`, lifted both the generated C and the final `-O2` / `-O3` machine binaries *back* into Lean 4 using formal instruction-set semantics ([`machine-checked`](https://github.com/posix4e/machine-checked) for x86-64 and `code-verification` for ARMv9.4-A), and compared the lifted code against our original definitions and against Bitcoin Core's [`libsecp256k1`](https://github.com/bitcoin-core/secp256k1).

What came back out of the binary lifter turned three layers into five. Even carefully written branchless Lean leaked secrets into places timing-only checks never look—stack slots spilled across cold allocator calls, reference-counted heap cells whose lifetimes outlived their callers, zeroing stores silently deleted by Clang `-O3` Dead Store Elimination (DSE), and debug assertions quietly left enabled by an Xcode project setting.

This chapter walks through every one of those traps and builds the five-layer defense that closes them:

| Layer | Where It Runs | What It Proves or Catches | What It Still Cannot See |
|---|---|---|---|
| **1. Functional Equivalence (`Ct = Spec`)** | `lake build` (Lean kernel) | Branchless word arithmetic computes the exact mathematical result for all inputs | Execution time, branches, cache addresses, stack spills, or heap residue |
| **2. Compiler Contracts (`Mini/Constant` + `@[secret]` on `@*`)** | `lean` / `lake build` (LCNF + `EmitC`) | Rejects secret branches, `Nat`, division, secret indexing, and `m_rc > 1` secret sharing; elides `isShared`; hoists allocations; emits `lean_memzero_explicit`, `no-sse`/`+nosimd`, `zero_call_used_regs`, and stack scrubs | Downstream C compiler bugs, linker outlining, or missing build flags (`-DNDEBUG`) |
| **3. Post-Link Binary Lifting (`Lean -> C -> Asm -> Lean`)** | CI post-build (`secrecy-audit` on ELF / Mach-O) | Lifts actual shipped bytes back to Lean; proves binary equivalence and checks register taint, `%rsp` stack-spill residue, and surviving zero-stores against `-O3` DSE | Microarchitectural silicon quirks (variable-latency multipliers without `DOITM`) |
| **4. Dynamic Binary & Silicon Gates (`CtCheck` + `dudect`)** | CI runtime (Valgrind + target hardware) | Exercises full signing pipeline with undefined-bit tracking and Welch's `|t|` timing across random and `2^-224` carry-boundary inputs, verified by mandatory failing `leak` controls | Untested input distributions if run without static binary coverage |
| **5. Verified Developer Workbench (`LeanNative` GUI)** | Local dev & PR artifacts | Unifies [`leancov`](https://github.com/LeanNative/leancov) branch coverage, Cognitive CRAP, and mutation survivors with lifted assembly taint and stack heatmaps under a proved UI badge invariant | Human threat-model blind spots outside the declared boundary |

---

## Layer 1: Functional Equivalence Proves the Math—and Nothing Else

Let's start with the sharpest possible demonstration of why a functional proof is necessary and completely insufficient for side channels.

In `code/vouch/VouchSecrecy/Ct.lean`, we represent a 256-bit secret value (a private scalar, a deterministic nonce, or a field element) as four 64-bit machine words (`Limb4`), and write two implementations of equality alongside branchless word selection:

<!-- snippet: code/vouch/VouchSecrecy/Ct.lean#ct_words -->
```lean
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
```

In Lean's logic, we can prove—using only Lean's standard axioms, with no `sorry` and no compiler-trust escape—both that our branchless masks match `if ... then ... else ...` and that `naiveSame4` and `ctEq4` are the *exact same function*:

<!-- snippet: code/vouch/VouchSecrecy/Ct.lean#ct_equiv -->
```lean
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
```

Look closely at `naiveSame4_eq_ctEq4`. Any specification theorem satisfied by `ctEq4` is also satisfied by `naiveSame4`, because in Lean's logic they return the exact same `Bool` for every `(a, b)`.

Yet when `SecpCt.Fe.same` (written with short-circuiting `&&`, just like `naiveSame4`) was compiled into Silo's attested x86-64 enclave binary, it emitted three `cmpq` + `jne` branches exiting as soon as limb 0, limb 1, or limb 2 differed. On an Intel Xeon Gold 6526Y (Emerald Rapids) host, [`dudect`](https://github.com/oreparaz/dudect) distinguished matching versus limb-0-mismatching inputs with a Welch t-statistic of **`|t| = 160.02`** in 50,000 measurements (anything past `4.5` is a timing leak). Meanwhile, `ctEq4` compiled to straight-line `xorq` + `orq` instructions with zero branches and measured **`|t| = 0.56`**.

Functional equivalence proves you didn't break the algebra when you removed the `if` statements. To keep secrets out of timing and out of memory, the compiler and the binary have to enter the loop.

---

## Four Ways a Functional Runtime Leaks Secrets Behind Your Back

When we audited `libsecp256k1` against compiled Lean 4 cryptographic code, four distinct failure modes showed up below the source level. Only the first one is classic variable-time control flow; the other three come from running cryptography inside an optimizing C compiler and a reference-counted functional runtime:

1. **Optimizer-invented branches and SIMD lane leaks.** Even when you write `ctSelect64` with bitwise masks in Lean or C, Clang's backend pattern-matches `(a & mask) | (b & ~mask)` back into a conditional select—or worse, converts `Bool` helpers into short-circuiting jumps and auto-vectorizes four adjacent `uint64_t` limb operations into 128-bit `%xmm` SIMD registers that lack architectural constant-time guarantees on several microarchitectures and persist across calls if left unscrubbed. (`libsecp256k1` blocks Clang from undoing bitmasks by routing mask words through an empty `asm volatile("" : "+r"(x))` value barrier in `secp256k1_int_cmov`.)
2. **Reference-counted heap sharing (`m_rc > 1`) defeats zeroization.** In `libsecp256k1`, every secret scalar and nonce lives in caller-owned stack structs or a pre-allocated context buffer and is explicitly wiped with `secp256k1_memczero` before returning. In standard Lean 4, a 4-limb structure is a heap-allocated `lean_ctor_object` with an `m_rc` header. If a secret value can ever be shared (`m_rc > 1`), no function consuming it dares overwrite its limbs with zeros—another caller might still hold a pointer to it. When `lean_dec_ref` eventually drops `m_rc` to zero, Lean hands the raw object straight back to the allocator freelist with every secret limb intact in RAM, while emitting atomic `lock sub` instructions whenever an object has crossed thread boundaries (`125` `lock`-prefixed instructions across 16 lifted `SecpCt` functions).
3. **Cold-path `isShared` allocator calls force stack spills.** Lean's signature functional-but-in-place optimization (`ExpandResetReuse`) turns `def feAdd (a b : Fe) : Fe` into a runtime exclusivity branch:
   ```c
   if (lean_is_exclusive(a)) {
     obj = a; // fast path: mutate limbs in place
   } else {
     lean_dec_ref(a);
     obj = lean_alloc_ctor(0, 0, 32); // cold path: call into allocator!
   }
   ```
   Look at what happens when `a`'s limbs were already loaded into caller-saved registers before that `if`: because the cold `else` branch contains a C function call (`lean_alloc_ctor`), the System V x86-64 ABI forces Clang `-O3` to **spill live secret limb registers onto `%rsp`-relative stack slots** across the call! In our binary audit of baseline `SecpCt`, `Fe.add` was 100% timing-clean (`0` secret branches) yet spilled secret limbs into `[%rsp - 64, %rsp - 56]` and returned without ever wiping them. `Fe.mul` left **`30` eight-byte stack slots** (`[%rsp - 296 .. %rsp - 48]`, 240 bytes of secret intermediate products) live on the stack after `retq`.
4. **Clang `-O3` Dead Store Elimination deletes naive wipes before `free`.** Suppose you try to fix heap residue by calling `memset(payload, 0, 32)` right before `free(obj)`. Under the ISO C abstract machine, writing to memory immediately before `free` has no observable effect, so LLVM's Dead Store Elimination deletes every single zero store! When we lifted both versions into Lean (`SiloAsm.HardenedProofs`), the naive `memset` + `free` function shrank from `49` ELF bytes to `13` bytes with **`0` zero stores**, whereas a volatile-pointer + `asm volatile("" : : "r"(p) : "memory")` wipe retained all **`4 × 8-byte` `movq $0` stores** ahead of `free`.

---

## Layer 2: Moving Secret Discipline Into the Compiler (`@[secret]` Built on `@*`)

In `silo-os`, our minimal runtime already checked its tiny low-level helpers (`Secret.equal` and `Secret.select`) before printing C by running `Mini/Constant.lean` over their `Mini/` AST—refusing any secret-dependent branch, loop condition, load/store address, array index, division, or opaque call—while `boot/early.c` flipped bit 0 (`UARCH_MISC_CTL_DOITM`) of `MSR_IA32_UARCH_MISC_CTL` whenever `MSR_ARCH_CAPABILITIES` advertised hardware data-independent timing.

To extend that protection from two runtime helpers to *all* curve, nonce, and signing code written in Lean 4, we added a first-class `@[secret]` compiler contract in a dedicated compiler branch (`lean4-secret`), built directly on top of compile-time uniqueness (`@* T` from `uniqueness-v2`) and non-escaping borrows (`@& T`).

### An Unexpected Twist: Why `@*` Uniqueness Mattered More for Secrets Than for Speed

Here is one of my favorite surprises from building Lean tools. When we first built `@*` compile-time uniqueness (`uniqueness-v2`, explored in Lean PR `#13180`) to eliminate runtime `lean_is_exclusive` (`isShared`) reference-count checks on destructive array updates, the wall-clock speedup on ordinary benchmarks was under 1%. Modern CPU branch predictors guess `m_rc == 1` almost every time for free, so deleting the untaken `else` branch barely moved throughput.

For `@[secret]` cryptography, that exact same cold `else` branch was the root cause of three security bugs at once!

As soon as we require every heap-allocated value inside a `@[secret]` function to enter either as a **uniquely owned `@* T`** (`m_rc == 1` guaranteed at compile time) or as a **non-escaping borrow `@& T`** (read-only limbs, zero `inc`/`dec` traffic), and forbid `dup` on secret heap objects:

- **Deterministic zeroization becomes sound.** Because no caller can hold a second alias to an `@* Fe` or `@* SecretBuffer`, dropping a consumed `@*` value emits an unconditional `lean_wipe_free_ctor(o, obj_sz)`—wiping every scalar payload byte via `lean_memzero_explicit` and freeing the cell immediately without touching `m_rc`.
- **The `isShared` branch and its cold allocator stack spills vanish.** `ExpandResetReuse` rewrites `reset`/`reuse` on `@*` parameters directly to in-place slot overwrites with **zero `lean_is_exclusive` branch** and **zero cold `lean_alloc_ctor` fallback**. When a `@[secret]` function constructs a genuinely fresh `@*` return object (`feAddFresh (a b : @& Fe) : @* Fe`), our LCNF pass hoists `lean_alloc_ctor` to the function entry *before* any secret limb projections are loaded into registers—eliminating allocator-induced stack spills altogether.
- **Zero atomic `lock` traffic.** Borrowed `@&` reads and unique `@*` consumes never touch shared reference counts.

### What the `@[secret]` Pass Enforces and Emits

Parameters of a `@[secret]` function default to secret taint unless explicitly marked `@pub T` (for public ceremony parameters like message lengths or public loop bounds), and intentional public outputs require an auditable `declassify% "reason" expr` site recorded in the module environment. Before C is emitted, `LCNF.Secret.Check` rejects:

1. Any `cases` / `if` branch whose scrutinee carries secret taint (pointing developers to `CT.select64` / `CT.barrier64`).
2. Any heap-allocated secret parameter lacking `@*` or `@&`, any `dup` (`inc`) of a secret heap value, or storing a secret into a boxed polymorphic container or global/closed constant (`ExtractClosed` is disabled on `@[secret]` bodies so constant secret tables cannot be hoisted to shared globals).
3. Any variable-length `Nat` / `Int` operation, secret-dependent integer division/modulo (`/` or `%`), float/SIMD conversion, secret array index, or call to a non-`@[secret]` function with secret arguments.

Here is what the `stage1` compiler prints when a developer or an AI agent makes any of those mistakes:

```text
secret_check.lean:15:4: error: @[secret] violation in `badBranch`:
  branch / pattern-match depends on secret value `_x.1`; use `CT.select64` / branchless masks instead

secret_check.lean:20:0: error: @[secret] violation in `badSharedParam`:
  secret heap parameter `a` must be uniquely owned (`@*`) or borrowed (`@&`);
  reference-counted sharing (`m_rc > 1`) prevents deterministic zeroization

secret_check.lean:33:13: error: @[secret] violation in `badDup`:
  secret heap value `a` cannot be duplicated/shared (`inc`); pass as `@&` borrow or consume `@*` linearly

secret_check.lean:45:2: error: @[secret] violation in `badNat`:
  disallowed operation `Nat.add` in `@[secret]` function: arbitrary-precision `Nat` uses
  variable-time GMP/heap limbs
```

When a `@[secret]` declaration passes all checks, `EmitC` attaches target-hardening attributes (`__attribute__((target("no-sse,no-mmx")))` on x86-64, `+nosimd` on ARM64, and `zero_call_used_regs("used-gpr")` where supported), inserts `lean_ct_barrier_u64` inline-assembly value barriers so Clang cannot turn `CT.select64` back into a branch, emits `lean_wipe_free_ctor` on every consumed `@*` object, and wraps functions that touch local stack state in a `noinline` body followed by `lean_scrub_stack` over the popped frame.

Compiling `@[secret] def feConsumeWipe (a : @* Fe) : UInt64` through `stage1` and `clang -O3` produces this exact x86-64 assembly—all four 8-byte `movq $0` wipe stores survive `-O3` DSE, `%rdi` is cleared before `retq`, and zero `isShared` or `%xmm` instructions appear:

```asm
l_feConsumeWipe:
  pushq   %rbx
  movq    8(%rdi), %rbx        ; read limb 0
  xorq    16(%rdi), %rbx       ; accumulate limb 1
  xorq    24(%rdi), %rbx       ; accumulate limb 2
  xorq    32(%rdi), %rbx       ; accumulate limb 3
  movq    $0, 8(%rdi)          ; wipe limb 0 (survives clang -O3 DSE!)
  movq    $0, 16(%rdi)         ; wipe limb 1
  movq    $0, 24(%rdi)         ; wipe limb 2
  movq    $0, 32(%rdi)         ; wipe limb 3
  #APP
  #NO_APP                      ; compiler memory barrier inside lean_memzero_explicit
  callq   lean_free_small_object
  movq    %rbx, %rax
  xorl    %edi, %edi           ; zero_call_used_regs scrubs secret pointer %rdi
  popq    %rbx
  retq
```

---

## Layer 3: Post-Link Binary Lifting (`Lean -> C -> Asm -> Lean`)

If `@[secret]` and `@*` already live in the Lean compiler, why not stop there?

Because **Lean stops at `.c`**. Half of the nastiest side-channel, size, and attestation surprises we uncovered only happen *after* `EmitC`, when Xcode (`LeanNative`) or `build-bare` (`silo-os`) runs Clang and links the final binary:

- **Missing `-DNDEBUG` in an Xcode project** left `lean_assert` macros live inside `lean.h` on an iOS ARM64 build of `SecpCt`: instruction count nearly doubled from **`16,697` to `32,210` ARM64 instructions**, `706` panic-branch paths appeared inside otherwise branchless helpers, and Apple Clang's machine outliner sliced `Fe.add` into **`24` outlined fragments**!
- **Embedded `$HOME` paths in non-`NDEBUG` headers** baked the build host's home directory string into `.rodata`, shifting Nitro Enclave `PCR0` measurements across machines compiling the exact same git commit.
- **Target ABI register budgets differ.** System V x86-64 gives Clang 6 callee-saved GPRs, while AAPCS64 gives 10; a function with zero spills on ARM64 can spill on x86-64 after an LLVM upgrade.

Bundling multi-gigabyte formal x86-64 and ARMv9.4-A instruction lifters inside `lean4` itself would bloat the compiler and still miss whatever flags Xcode or the linker passed downstream. Instead, the cleanest architecture splits the job in two connected by a tiny `.secret.json` manifest:

1. **Inside the compiler (`@[secret]` + `@*`):** enforces source-level secrecy and unique ownership, emits hardened C, and writes `.secret.json` listing every `@[secret]` symbol and which ABI registers enter carrying secrets versus `@pub` values.
2. **Post-build binary measurement & lifting tool (for `LeanNative` and `silo-os`):** reads `.secret.json` alongside the final linked iOS `.app` Mach-O or enclave ELF/`bzImage`, decodes the actual machine instructions into Lean (`machine-checked` `Lprog` on x86-64, `code-verification` `Arm64` on ARM64), checks instruction/spill/wipe regressions, proves lifted binary equivalence (`80` lifted x86-64 binary records in `LeanAsm`, including the 1,027-instruction `-O3` `Fe.mul` verified across 17 modular cut points), and runs a proved binary taint and residue auditor (`secrecy-audit`).

### Proving the Binary Taint, Stack-Residue, and DSE Wipe Checker in `code/vouch/`

To make the mechanics of `secrecy-audit` completely concrete and machine-checked, `code/vouch/VouchSecrecy/Audit.lean` models a lifted machine micro-op stream tracking register taint, `%rsp`-relative stack slots, and heap zero-stores (distinguishing an explicit DSE-proof wipe from a naive `memset` eliminated before `free`):

<!-- snippet: code/vouch/VouchSecrecy/Audit.lean#taint_model -->
```lean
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
```

The computable checker `audit` steps an abstract state (`AbsState`) across every lifted instruction. It rejects secret-dependent conditional jumps, secret memory addresses, variable-time divisions, any `freeHeap` whose cell still carries `.sec` taint (because it was never wiped or its naive `memset` was deleted by DSE), and—at function return—any stack slot still holding `.sec` taint:

<!-- snippet: code/vouch/VouchSecrecy/Audit.lean#audit_fn -->
```lean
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
```

Unlike `Mini/Constant.lean` in our earlier prototype—which was a useful check with no soundness theorem—because `audit` and `execProg` are both pure Lean definitions, we prove non-interference and stack-residue soundness directly in the kernel: whenever `audit prog secretRegs = .clean`, any two executions with identical public inputs and arbitrary secret inputs produce the **exact same observable branch/address/division trace** and leave **every stack slot independent of the secrets**:

<!-- snippet: code/vouch/VouchSecrecy/Audit.lean#noninterference -->
```lean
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
```

And following our rule from Chapter 1—*never trust a detector that hasn't failed on purpose*—we prove at compile time that `audit` accepts the hardened sequence while rejecting all three real bug classes (`Fe.same` branch leak, cold-allocator unwiped stack spill, and Clang `-O3` DSE-deleted `memset` before `free`):

<!-- snippet: code/vouch/VouchSecrecy/Audit.lean#negative_controls -->
```lean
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
```

When we ran the full x86-64 `secrecy-audit` binary gate across our six `stage1`-compiled `@[secret]` functions (`feAddInPlace`, `feAddFresh`, `feChoose`, `feCtEq`, `feConsumeWipe`, and `feMulScrub` at `clang -O3`), every single one came back `CLEAN`: `0` `%xmm` SIMD ops, `0` `isShared` branches, `0` `lock` decrements, `0` unwiped stack slots, cleared caller-saved GPRs, and all `4 × 8-byte` wipe stores intact.

---

## Layer 4: Dynamic Binary & Silicon Gates (`CtCheck` + `dudect`)

Even with a compiler contract and a static binary lifter, two things still have to be tested by actually running the compiled bytes:

1. **Whole-pipeline composition under Valgrind (`CtCheck`).** Static single-function or bounded-depth call checks can miss subtle plumbing across serialization, hashing, and runtime glue. In `CtCheck`, we link the exact minimal runtime (`build-min`) that ships inside the `silo-os` enclave, mark the 32-byte private key and per-signature auxiliary randomness as *undefined* in Valgrind Memcheck (`VALGRIND_MAKE_MEM_UNDEFINED`), run full public-key derivation, signing, verification, and key tweaking, and mark only the published signature and public key defined again before checking correctness. If any branch condition or load/store address anywhere in the binary depended on a single secret bit, Valgrind exits with code `9` and fails CI.
   Right beside `valgrind --error-exitcode=9 ct-check-min 32`, CI runs `valgrind --error-exitcode=9 ct-check-min leak`, which intentionally branches on bit 0 of byte 5 of a marked secret key (`if secret[5]! &&& 1 == 1 then ...`) and *must* fail with exit code `9`. Without that negative control, a binary accidentally compiled without Valgrind headers (`silo_ct_watched == 0`) would print `"passed"` forever while nothing watched.
2. **Real silicon timing (`dudect`) and the `2^-224` boundary lesson.** Static instruction models assume instructions like `mulx`, `imulq`, `shrx`, and `cmov` run in data-independent time—a hardware promise (`DOITM`) that only real silicon can confirm. Across 28 compiled test binaries on our Intel Xeon Gold 6526Y (Emerald Rapids) host (`500,000` cycle-counter traces per binary via `rdtscp` + `lfence`), all 24 constant-time primitives stayed well below the `4.5` threshold (`max |t| = 3.84`), while all 4 intentional leak controls failed immediately (`|t| = 19.65` to `169.36`).
   Just as instructive was *why* dynamic timing alone cannot replace Layer 3's static binary audit: in 256-bit field canonicalization (`Fe.normalize`), the reduction carry triggers when the top three 64-bit limbs equal `0xffff_ffff_ffff_ffff`—an event of probability `2^-192` to `2^-224` under uniform random inputs! Uniform random `dudect` inputs will *never* exercise that boundary in the lifetime of the universe. Only because the static lifter reads every branch and our `dudect` harness explicitly pairs all-zero against near-modulus (`p - 1`, `p`, `p + 1`) boundary classes do both sides cover each other's blind spots.

---

## Layer 5: Making It Legible—A Verified `LeanNative` Developer Workbench

Security tools fail in practice when developers have to piece together grep logs, raw `objdump -d` listings, and cryptic CI failures across three terminals. And visual dashboards fail when pretty green status pills drift out of sync with what the underlying checks actually proved.

Because we already have `LeanNative` (rendering native Mac Catalyst and iOS interfaces from a pure Lean `Model → Html Msg` view with zero Swift) and [`leancov`](https://github.com/LeanNative/leancov) (measuring true source-level branch coverage, McCabe CRAP, Cognitive Complexity, and surviving AST mutants without C-codegen noise), we can unify source quality and binary secrecy into one pure-Lean developer workbench—and **prove its UI cannot lie**.

For each declaration in a workspace, the workbench joins `leancov`'s `sites.json` / `.cov` profile with `.secret.json`, the lifted assembly trace from `secrecy-audit`, and `dudect` telemetry:

- **Left sidebar (Triage):** Ranks functions by failure severity and Cognitive CRAP—flagging `BRANCH LEAK`, `STACK SPILL`, `WIPE DSE'd`, surviving mutants, or uncovered source branches.
- **Synchronized 3-pane inspector:** Clicking a Lean expression highlights its `stage1`-emitted C and its lifted x86-64 / ARM64 instructions side by side, with an interactive instruction scrubber showing live register taint (`Pub` vs. `Sec`) and an `%rsp` stack-frame strip where spilled secret slots glow red until scrubbed green before `ret`.

Most importantly, in `code/vouch/VouchSecrecy/Workbench.lean`, we prove the UI badge rule itself (`secret_badge_positive_iff`), backed by our axiom gate (`VouchSecrecy/Gate.lean`):

<!-- snippet: code/vouch/VouchSecrecy/Workbench.lean#workbench_spec -->
```lean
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
```

And just as in Chapter 1, `VouchSecrecy/Gate.lean` locks every theorem in this chapter behind `#assert_axioms` and `#assert_all_axioms`:

<!-- snippet: code/vouch/VouchSecrecy/Gate.lean#secrecy_gate -->
```lean
#assert_axioms VouchSecrecy.ctSelect64_spec
#assert_axioms VouchSecrecy.ctChoose4_spec
#assert_axioms VouchSecrecy.naiveSame4_eq_ctEq4
#assert_axioms VouchSecrecy.ctEq4_iff_eq
#assert_axioms VouchSecrecy.audit_clean_noninterference
#assert_axioms VouchSecrecy.hardenedProg_clean
#assert_axioms VouchSecrecy.branchLeakProg_caught
#assert_axioms VouchSecrecy.unwipedSpillProg_caught
#assert_axioms VouchSecrecy.dseDeletedWipeProg_caught
#assert_axioms VouchSecrecy.secret_badge_positive_iff
#assert_all_axioms VouchSecrecy
```

---

## Key Takeaways

1. **Functional equivalence (`Ct = Spec`) proves the algebra and nothing about the machine.** Short-circuiting equality and branchless equality satisfy the exact same functional specification (`naiveSame4_eq_ctEq4`), while one leaks secret limbs at `|t| = 160` on real silicon.
2. **Secrets require unique ownership (`@*`), not reference counting (`m_rc > 1`).** Removing `isShared` barely speeds up ordinary functional arrays when hardware branch predictors guess `m_rc == 1`, yet for `@[secret]` values `@*` uniqueness is what makes immediate zeroization sound, deletes atomic `lock` traffic, and eliminates cold-path allocator stack spills.
3. **Keep source contracts in the compiler and binary measurement post-link.** Lean stops at `.c`; a standalone post-build lifter (`Lean -> C -> Asm -> Lean`) catches what Clang `-O3` DSE, Xcode missing `-DNDEBUG`, machine outlining, and target register pressure actually emitted into the final Mach-O or enclave image.
4. **Every side-channel and zeroization gate needs a negative control that fails on purpose.** Pair static binary non-interference with `ct-check-min leak`, DSE-deleted wipe controls, and boundary-class hardware `dudect` runs—and never call a test of one build a universal proof, or a source proof a check of silicon.

---

## References

- [`bitcoin-core/secp256k1`](https://github.com/bitcoin-core/secp256k1): Constant-time elliptic-curve cryptography in C (`secp256k1_int_cmov` inline-assembly value barriers, `secp256k1_memczero`, and `ctime_tests.c` Valgrind undefinedness harness).
- [`lean-unique`](https://posix4e.github.io/lean-unique/): Compile-time uniqueness (`@*`) and `@[secret]` zeroization and constant-time codegen experiments in Lean 4 (`uniqueness-v2` / `secret-v1`).
- [`silo-os`](https://github.com/posix4e/silo-os): Minimal Lean 4 enclave runtime (`Mini/Constant.lean`, `Secret.lean`, and `MSR_IA32_UARCH_MISC_CTL` `DOITM` initialization in `boot/early.c`).
- Oscar Reparaz, Josep Balasch, and Ingrid Verbauwhede, ["dude, is my code constant time?"](https://eprint.iacr.org/2016/1123) (`dudect`, DATE 2017).
- Adam Langley, [`ctgrind`](https://github.com/agl/ctgrind) (2010): Checking constant-time code using Valgrind Memcheck's undefined-value bit tracking.
- Intel Corporation, [*Data Operand Independent Timing Instruction Set Architecture (DOIT) Guidance*](https://www.intel.com/content/www/us/en/developer/articles/technical/software-security-guidance/best-practices/data-operand-independent-timing-isa-guidance.html).
