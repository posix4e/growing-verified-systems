import Lean.Elab.Command
import Lean.Util.CollectAxioms
import Lean.Compiler.ImplementedByAttr
import Lean.Compiler.ExternAttr
import Lean.Compiler.CSimpAttr
import Lean.Compiler.InitAttr
import Lean.Meta.Eqns
import Lean.Compiler.Old

/-! # Vouch.Audit: The checks behind the axiom gate and `scripts/check-core`

Everything here reads the elaborated environment: the constants Lean actually checked, the
attributes it actually recorded, and the import graph it actually loaded. Nothing reads source
text, so no spelling of an import or an attribute can hide from it.

The toolchain's own modules (`Init`, `Std`, `Lean`) are trusted and not looked into. Every
other constant a gated root leads to is checked, wherever it is declared. -/

namespace VouchAudit
open Lean

def allowedAxioms : Array Name := #[``propext, ``Quot.sound, ``Classical.choice]

/-- Module-name prefixes whose constants are trusted and not looked into. -/
def toolchain : Array Name := #[`Init, `Std, `Lean]

/-- The module a constant was imported from; `none` for the file being elaborated. -/
def moduleOf? (env : Environment) (n : Name) : Option Name :=
  (env.getModuleIdxFor? n).bind fun i => env.header.moduleNames[i.toNat]?

def inModules (prefixes : Array Name) (m : Name) : Bool :=
  prefixes.any (·.isPrefixOf m)

def isTrusted (env : Environment) (trusted : Array Name) (n : Name) : Bool :=
  match moduleOf? env n with
  | some m => inModules trusted m
  | none => false

/-- The action that sets `n`'s compiled value at start-up, if it has `@[init]` or
`@[builtin_init]`. The kernel never sees that value. -/
def initFnOf? (env : Environment) (n : Name) : Option Name :=
  (getInitFnNameFor? env n).orElse fun _ => getBuiltinInitFnNameFor? env n

/-- The constants `n` leads to in one step, in its proof term or in the code compiled for it:
what its type and value mention, the body of a `partial` definition (which the value does not
mention), an `@[implemented_by]` target, a `@[csimp]` replacement, and an `@[init]` action. -/
def successors (env : Environment) (n : Name) : Array Name := Id.run do
  let mut out : Array Name := #[]
  if let some ci := env.find? n then
    out := ci.getUsedConstantsAsSet.toArray
  if let some impl := Compiler.getImplementedBy? env n then
    out := out.push impl
  if env.contains (Compiler.mkUnsafeRecName n) then
    out := out.push (Compiler.mkUnsafeRecName n)
  if let some replacement := (Compiler.CSimp.ext.getState env).map.find? n then
    out := out.push replacement.toDeclName
  if let some initFn := initFnOf? env n then
    out := out.push initFn
  return out

/-- Every untrusted constant reachable from `roots` through `successors`. -/
def closure (env : Environment) (trusted : Array Name) (roots : Array Name) : Array Name :=
  Id.run do
    let mut seen : NameSet := {}
    let mut todo : Array Name := roots
    let mut out : Array Name := #[]
    while !todo.isEmpty do
      let n := todo.back!
      todo := todo.pop
      if seen.contains n || isTrusted env trusted n then
        continue
      seen := seen.insert n
      out := out.push n
      for m in successors env n do
        unless seen.contains m do
          todo := todo.push m
    return out.qsort Name.lt

def isOpaque (env : Environment) (n : Name) : Bool :=
  match env.find? n with
  | some (.opaqueInfo _) => true
  | _ => false

/-- What is wrong with each constant reachable from `roots`: a disallowed axiom underneath it,
or compiled code that is not the definition the proofs talk about (`implemented_by`, `extern`,
`unsafe`, `init`, a `_unsafe_rec` body beside a definition that is not `partial`, and `opaque`,
which is what `partial` elaborates to). `partialOk` names the `partial` definitions that are
accepted, by their full names, so a `private` one cannot be listed; each must be reached, so
the list cannot go stale.
Returns the offenders and the number of constants checked. -/
def offenders (trusted : Array Name) (partialOk : Array Name) (roots : Array Name) :
    CoreM (Array String × Nat) := do
  let env ← getEnv
  let names := closure env trusted roots
  let mut out : Array String := #[]
  for n in names do
    for a in ← collectAxioms n do
      unless allowedAxioms.contains a do
        out := out.push s!"{n} depends on {a}"
    if let some impl := Compiler.getImplementedBy? env n then
      out := out.push s!"{n} is implemented_by {impl}"
    if isExtern env n then
      out := out.push s!"{n} is extern"
    if let some initFn := initFnOf? env n then
      out := out.push s!"{n} is replaced at start-up by {initFn}"
    if isOpaque env n then
      unless partialOk.contains n do
        out := out.push s!"{n} is opaque"
    else if let some ci := env.find? n then
      -- The unsafe body of a `partial` definition is covered by the verdict on that definition.
      let partialBody := n == Compiler.mkUnsafeRecName n.getPrefix && isOpaque env n.getPrefix
      if ci.isUnsafe && !partialBody then
        out := out.push s!"{n} is unsafe"
      -- The compiler runs `n._unsafe_rec` in place of `n` whenever a constant of that name exists.
      -- Lean makes one for a recursive definition; beside any other it was written by hand.
      if env.contains (Compiler.mkUnsafeRecName n) && !(← Meta.isRecursiveDefinition n) then
        out := out.push s!"{n} is compiled from {Compiler.mkUnsafeRecName n}, not from its definition"
  for p in partialOk do
    unless names.any fun n => n == p && isOpaque env n do
      out := out.push s!"{p} is listed under allowing_partial but is not a partial definition reached from the roots"
  return (out, names.size)

/-- The transitive imports of module `m`, from the import graph the environment was built from. -/
def importClosure (env : Environment) (m : Name) : Array Name := Id.run do
  let mut seen : NameSet := {}
  let mut todo : Array Name := #[m]
  let mut out : Array Name := #[]
  while !todo.isEmpty do
    let cur := todo.back!
    todo := todo.pop
    if seen.contains cur then
      continue
    seen := seen.insert cur
    unless cur == m do
      out := out.push cur
    if let some idx := env.getModuleIdx? cur then
      if let some data := env.header.moduleData[idx.toNat]? then
        for imp in data.imports do
          todo := todo.push imp.module
  return out.qsort Name.lt

/-- Constants declared in one of `modules`. -/
def declaredIn (env : Environment) (modules : Array Name) : Array Name :=
  let names := env.constants.fold (init := #[]) fun acc n _ =>
    match moduleOf? env n with
    | some m => if modules.contains m then acc.push n else acc
    | none => acc
  names.qsort Name.lt

/-- Toolchain functions with a pure type and a side effect. -/
def impureByName : Array Name :=
  #[``dbgTrace, ``dbgTraceVal, ``dbgTraceIfShared, ``dbgStackTrace, ``dbgSleep]

/-- Whether toolchain constant `c` is part of `IO`: `IO`, `BaseIO`, `EIO`, `ST`, files, processes,
tasks, references, and everything else declared under `Init.System`. -/
def isEffect (env : Environment) (c : Name) : Bool :=
  impureByName.contains c ||
    match moduleOf? env c with
    | some m => (`Init.System).isPrefixOf m
    | none => false

/-- For each module that `m` itself imports and that is neither in `Init` nor in `own`: that
module, and the modules outside `Init` and `own` it brings in. -/
def foreignImports (env : Environment) (own : Array Name) (m : Name) :
    Array (Name × Array Name) := Id.run do
  let foreign (i : Name) : Bool := !(inModules #[`Init] i || own.contains i)
  let some idx := env.getModuleIdx? m | return #[]
  let some data := env.header.moduleData[idx.toNat]? | return #[]
  let mut out := #[]
  for imp in data.imports do
    if foreign imp.module then
      out := out.push (imp.module, (importClosure env imp.module).filter foreign)
  return out

def describeForeign (kind : String) (m : Name) (hit : Name × Array Name) : String :=
  let more := if hit.2.isEmpty then "" else
    s!", and through it {hit.2.size} more: {", ".intercalate (hit.2.toList.map toString)}"
  s!"{kind} module {m} imports {hit.1}, which is outside Init and the {kind}{more}"

syntax partialClause := " allowing_partial " ident+

def partialClauseNames (stx : TSyntax ``partialClause) : Array Name :=
  match stx with
  | `(partialClause| allowing_partial $ids*) => ids.map (·.getId)
  | _ => #[]

end VouchAudit

open Lean Elab Command in
elab "#assert_axioms " id:ident : command => do
  let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let axs ← liftCoreM <| collectAxioms n
  for a in axs do
    unless VouchAudit.allowedAxioms.contains a do
      throwError "{n} depends on disallowed axiom {a}"
  logInfo m!"{n} OK, axioms: {axs.toList}"

/- Every constant under the given namespaces, definitions as well as theorems, and every
constant outside the toolchain that any of them leads to, must depend only on the allowed
axioms, and none may run different compiled code than the definition the proofs talk about
(`implemented_by`, `extern`, `unsafe`, `opaque`/`partial`, or a `csimp` rewrite to any of those).
Code at the edge may loop forever, so `allowing_partial` names the `partial` definitions that
are accepted; any other `partial` or `opaque` constant fails. -/
open Lean Elab Command in
elab "#assert_all_axioms" nss:ident+ allow:(VouchAudit.partialClause)? : command => do
  let roots : Array Name := nss.map (·.getId)
  let partialOk : Array Name := match allow with
    | some stx => VouchAudit.partialClauseNames stx
    | none => #[]
  let env ← getEnv
  let names : Array Name := env.constants.fold (init := #[]) fun acc n _ =>
    if roots.contains (privateToUserName n).getRoot then acc.push n else acc
  let (offenders, checked) ← liftCoreM <|
    VouchAudit.offenders VouchAudit.toolchain partialOk names
  let where_ := ", ".intercalate (roots.toList.map toString)
  unless offenders.isEmpty do
    throwError "gate failed for {offenders.size} constant(s) under {where_}: {offenders.toList}"
  logInfo m!"all constants OK: {checked} checked under and reachable from {where_}"

/- The same gate for an executable: everything its entry point leads to. -/
open Lean Elab Command in
elab "#assert_exe_axioms " id:ident allow:(VouchAudit.partialClause)? : command => do
  let root ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let partialOk : Array Name := match allow with
    | some stx => VouchAudit.partialClauseNames stx
    | none => #[]
  let (offenders, checked) ← liftCoreM <|
    VouchAudit.offenders VouchAudit.toolchain partialOk #[root]
  unless offenders.isEmpty do
    throwError "gate failed for {offenders.size} constant(s) reachable from {root}: {offenders.toList}"
  logInfo m!"all constants OK: {checked} checked reachable from {root}"

/- `scripts/check-core`, core half. The listed modules are the core. Their import closure must
stay inside `Init` and the core itself; nothing they declare may mention `IO` in any form; and
everything they declare must pass the axiom gate. -/
open Lean Elab Command in
elab "#assert_core_seam" mods:ident+ : command => do
  let core : Array Name := mods.map (·.getId)
  let env ← getEnv
  let mut bad : Array String := #[]
  for m in core do
    if (env.getModuleIdx? m).isNone then
      bad := bad.push s!"core module {m} was not imported, so nothing was checked"
    for hit in VouchAudit.foreignImports env core m do
      bad := bad.push (VouchAudit.describeForeign "core" m hit)
  let decls := VouchAudit.declaredIn env core
  for n in decls do
    for c in VouchAudit.successors env n do
      if VouchAudit.isEffect env c then
        bad := bad.push s!"{n} uses {c}, which is IO"
  let (offenders, _) ← liftCoreM <| VouchAudit.offenders VouchAudit.toolchain #[] decls
  bad := bad ++ offenders
  for b in bad do
    logError m!"check-core FAIL: {b}"
  if bad.isEmpty then
    logInfo m!"check-core: OK ({core.size} core modules, {decls.size} constants: imports stay inside Init and the core, no IO, and no sorry, extra axiom, implemented_by, extern, unsafe or opaque)"

/- `scripts/check-core`, oracle half. The listed modules are the oracle. Their import closure
must stay inside `Init` and the oracle itself, so they cannot refer to any declaration of the
core. This is a statement about imports and references only: it does not look at whether the
oracle's logic was copied from the core. -/
open Lean Elab Command in
elab "#assert_oracle_seam" mods:ident+ : command => do
  let oracle : Array Name := mods.map (·.getId)
  let env ← getEnv
  let mut bad : Array String := #[]
  for m in oracle do
    if (env.getModuleIdx? m).isNone then
      bad := bad.push s!"oracle module {m} was not imported, so nothing was checked"
    for hit in VouchAudit.foreignImports env oracle m do
      bad := bad.push (VouchAudit.describeForeign "oracle" m hit)
  for b in bad do
    logError m!"check-core FAIL: {b}"
  if bad.isEmpty then
    logInfo m!"check-core: OK ({oracle.size} oracle modules import nothing outside Init and themselves, so they refer to no declaration of the core; whether their logic was copied from it is not checked)"
