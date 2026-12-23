import Vouch.Audit
import VouchCosigner.Main

/-! # VouchCosigner.Gate: Axiom gate for the co-signer executable

Everything `main` leads to, outside the toolchain, must pass the same gate as the core: the
binary that answers on the socket must run the `handleBytes` the proofs are about, not a swap.
The three socket loops are `partial`; no theorem mentions them, and nothing else may be. -/

#assert_exe_axioms main allowing_partial
  VouchCosigner.readFrame VouchCosigner.serveClient VouchCosigner.acceptLoop
