import Lean.Elab.Command
import Lean.Util.CollectAxioms
import Lean.Compiler.ImplementedByAttr
import Lean.Compiler.ExternAttr
import Vouch.Proofs
import VouchCore.WireProofs

/-! # Vouch.Gate: Axiom gate enforcing zero `sorry`, zero extra axioms, and no swapped implementations -/

namespace Vouch.Gate
open Lean

def allowedAxioms : Array Name := #[``propext, ``Quot.sound, ``Classical.choice]

end Vouch.Gate

open Lean Elab Command in
elab "#assert_axioms " id:ident : command => do
  let n ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let axs ← liftCoreM <| collectAxioms n
  for a in axs do
    unless Vouch.Gate.allowedAxioms.contains a do
      throwError "{n} depends on disallowed axiom {a}"
  logInfo m!"{n} OK, axioms: {axs.toList}"

/- Every constant under the given namespaces, definitions as well as theorems, must depend
only on the allowed axioms, and none may swap in different compiled code than the definition
the proofs talk about (`implemented_by`, `extern`, `unsafe`). -/
open Lean Elab Command in
elab "#assert_all_axioms" nss:ident+ : command => do
  let roots : Array Name := nss.map (·.getId)
  let env ← getEnv
  let names : Array Name := env.constants.fold (init := #[]) fun acc n _ =>
    if roots.contains (privateToUserName n).getRoot then acc.push n else acc
  let names := names.qsort Name.lt
  let mut offenders : Array String := #[]
  for n in names do
    let axs ← liftCoreM <| collectAxioms n
    for a in axs do
      unless Vouch.Gate.allowedAxioms.contains a do
        offenders := offenders.push s!"{n} depends on {a}"
    if let some impl := Compiler.getImplementedBy? env n then
      offenders := offenders.push s!"{n} is implemented_by {impl}"
    if isExtern env n then
      offenders := offenders.push s!"{n} is extern"
    if let some ci := env.find? n then
      if ci.isUnsafe then
        offenders := offenders.push s!"{n} is unsafe"
  let where_ := ", ".intercalate (roots.toList.map toString)
  unless offenders.isEmpty do
    throwError "gate failed for {offenders.size} constant(s) under {where_}: {offenders.toList}"
  logInfo m!"all constants OK: {names.size} checked under {where_}"

-- #region gate
#assert_axioms Vouch.step_approved_iff
#assert_axioms Vouch.step_approves
#assert_axioms Vouch.apply_refused
#assert_axioms Vouch.approvals_safe
#assert_axioms VouchCore.decodeReq_encodeReq
#assert_axioms VouchCore.decodeResp_encodeResp
#assert_axioms VouchCore.handleReq_refused_unchanged
#assert_axioms VouchCore.wire_approvals_safe
#assert_axioms VouchCore.bytes_approvals_safe
#assert_all_axioms Vouch VouchCore
-- #endregion gate
