import Lean.Elab.Command
import Lean.Util.CollectAxioms
import Vouch.Proofs

/-! # Vouch.Gate: Axiom gate enforcing zero `sorry` and zero unproved escapes -/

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

open Lean Elab Command in
elab "#assert_all_axioms" nss:ident+ : command => do
  let roots : Array Name := nss.map (·.getId)
  let env ← getEnv
  let thms : Array Name := env.constants.fold (init := #[]) fun acc n ci =>
    match ci with
    | .thmInfo _ => if roots.contains (privateToUserName n).getRoot then acc.push n else acc
    | _ => acc
  let thms := thms.qsort Name.lt
  let mut offenders : Array String := #[]
  for n in thms do
    let axs ← liftCoreM <| collectAxioms n
    for a in axs do
      unless Vouch.Gate.allowedAxioms.contains a do
        offenders := offenders.push s!"{n} depends on {a}"
  let where_ := ", ".intercalate (roots.toList.map toString)
  unless offenders.isEmpty do
    throwError "disallowed axiom in {offenders.size} theorem(s) under {where_}: {offenders.toList}"
  logInfo m!"all theorems OK: {thms.size} checked under {where_}"

-- #region gate
#assert_axioms Vouch.Ledger.init_inv
#assert_axioms Vouch.step_approved_per_request
#assert_axioms Vouch.step_approved_inv
#assert_axioms Vouch.apply_preserves_inv
#assert_axioms Vouch.run_preserves_inv
#assert_all_axioms Vouch
-- #endregion gate
