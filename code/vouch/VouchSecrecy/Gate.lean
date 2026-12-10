import Vouch.Gate
import VouchSecrecy.Ct
import VouchSecrecy.Audit
import VouchSecrecy.Workbench

/-! # VouchSecrecy.Gate: Axiom gate for Chapter 15 proofs -/

-- #region secrecy_gate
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
-- #endregion secrecy_gate
