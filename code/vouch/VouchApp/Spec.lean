import LeanNative.Spec
import LeanNative.Proofs.Spec
import LeanNative.Proofs.Cmd
import VouchCore.Proofs
import VouchApp.Core

/-! # VouchApp.Spec: Machine-checked UI session & command-origin invariants

Proves `LeanNative.Spec VouchApp.pureApp` and `LeanNative.CmdSpec VouchApp.cmdApp`, deriving three
end-to-end properties over every reachable UI trace (even under arbitrary host/network answers):

1. **View handler soundness (`view_sat`):** No UI control in any view can forge a `.host` message,
   and `"Approve with Face ID"` can only dispatch when the vault is configured and idle.
2. **No co-sign without Face ID (`cosigner_cmd_requires_biometric`):** Over any trace of user events
   and host answers, `Cmd.cosignApprove req` is emitted *only* on `Input.host .biometricSucceeded`
   when `req` was waiting in `.awaitingBiometric req` on a configured vault.
3. **Reachable UI ledger safety (`reachable_spends_safe`):** Every reachable UI session's
   `approvedSpends` list satisfies `VouchCore.Safe m.limits m.approvedSpends`. -/

namespace VouchApp
open LeanNative VouchCore

theorem empty_safe (lim : Limits) : Safe lim [] :=
  ⟨fun _ h => by simp at h, List.Pairwise.nil, fun _ => Nat.zero_le _, Nat.zero_le _⟩

-- #region app_spec
/-- Invariant preserved across every reachable `VouchApp` model. -/
structure Inv (m : Model) : Prop where
  /-- Co-signing is only active while `biometricVerified = true` on a configured vault. -/
  authGate :
    match m.phase with
    | .awaitingCosigner _ => m.biometricVerified = true ∧ m.configured = true
    | .awaitingBiometric _ => m.biometricVerified = false ∧ m.configured = true
    | .configuring _ _ => m.biometricVerified = false
    | .idle => m.biometricVerified = false
  /-- The UI's local ledger always tracks the session's approved spend list. -/
  tracks : Tracks m.limits m.localLedger m.approvedSpends
  /-- Every spend recorded as approved in the UI satisfies all four `VouchCore.Safe` caps. -/
  safe : Safe m.limits m.approvedSpends

/-- What a UI event dispatched from `view m` is allowed to emit: never a `.host` answer, and
action buttons only when their state guards hold. -/
def Target (m : Model) : Msg → Prop
  | .host _ => False
  | .requestBiometricApproval => m.configured = true ∧ m.phase = .idle
  | .createVault => m.phase = .idle
  | _ => True
-- #endregion app_spec

theorem init_inv : Inv pureApp.init :=
  ⟨rfl, Vouch.Tracks.init _, empty_safe _⟩

theorem update_inv (msg : Msg) (m : Model) (h : Inv m) : Inv (update msg m) := by
  cases msg with
  | setVaultName _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setMaxPerRequest _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setMaxPerWindow _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setWindowBlocks _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setMaxLifetime _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setRecipient _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setAmount _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | setBlock _ => exact ⟨h.authGate, h.tracks, h.safe⟩
  | createVault =>
    unfold update
    by_cases hp : (m.phase == .idle) = true
    · simp [hp]
      exact ⟨rfl, h.tracks, h.safe⟩
    · simp [hp]
      exact h
  | requestBiometricApproval =>
    unfold update
    by_cases hc : (m.configured && m.phase == .idle) = true
    · have hcfg : m.configured = true := by
        simp [Bool.and_eq_true] at hc
        exact hc.1
      simp [hc]
      exact ⟨⟨rfl, hcfg⟩, h.tracks, h.safe⟩
    · simp [hc]
      exact h
  | host hmsg =>
    cases hmsg with
    | keychainStored => exact ⟨h.authGate, h.tracks, h.safe⟩
    | vaultConfigured name lim =>
      unfold update
      cases hph : m.phase with
      | configuring en el =>
        by_cases heq : (name == en && lim == el) = true
        · simp [hph, heq]
          exact ⟨rfl, Vouch.Tracks.init lim, empty_safe lim⟩
        · simp [hph, heq]
          exact h
      | _ =>
        simp [hph]
        exact h
    | biometricSucceeded =>
      unfold update
      cases hph : m.phase with
      | awaitingBiometric req =>
        by_cases hcfg : m.configured = true
        · simp [hph, hcfg]
          exact ⟨⟨rfl, rfl⟩, h.tracks, h.safe⟩
        · simp [hph, hcfg]
          exact ⟨rfl, h.tracks, h.safe⟩
      | _ =>
        simp [hph]
        exact h
    | biometricFailed =>
      unfold update
      cases hph : m.phase with
      | awaitingBiometric _ =>
        simp [hph]
        exact ⟨rfl, h.tracks, h.safe⟩
      | _ =>
        simp [hph]
        exact h
    | cosignerApproved remoteLedger authTag =>
      unfold update
      cases hph : m.phase with
      | awaitingCosigner req =>
        by_cases hcb : (m.configured && m.biometricVerified) = true
        · simp only [hph, hcb, ↓reduceIte]
          cases hstep : VouchCore.step m.limits m.localLedger req with
          | approved expectedLedger =>
            by_cases hrem : (remoteLedger == expectedLedger) = true
            · simp only [hrem, ↓reduceIte]
              obtain ⟨ht', hs'⟩ := Vouch.step_approved_safe h.tracks h.safe hstep
              exact ⟨rfl, ht', hs'⟩
            · simp [hrem]
              exact ⟨rfl, h.tracks, h.safe⟩
          | refused _ =>
            simp
            exact ⟨rfl, h.tracks, h.safe⟩
        · simp [hph, hcb]
          exact ⟨rfl, h.tracks, h.safe⟩
      | _ =>
        simp [hph]
        exact h
    | cosignerRefused _ =>
      unfold update
      cases hph : m.phase with
      | awaitingCosigner _ =>
        simp [hph]
        exact ⟨rfl, h.tracks, h.safe⟩
      | _ =>
        simp [hph]
        exact h
    | cosignerOffline =>
      unfold update
      cases hph : m.phase with
      | configuring _ _ =>
        simp [hph]
        exact ⟨rfl, h.tracks, h.safe⟩
      | awaitingCosigner _ =>
        simp [hph]
        exact ⟨rfl, h.tracks, h.safe⟩
      | _ =>
        simp [hph]
        exact h

private theorem auditRow_sat (P : Msg → Prop) (e : AuditEntry) : Html.Sat P (auditRow e) := by
  unfold auditRow Html.tone Html.decor
  apply Html.Sat.col
  intro c hc
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl
  · exact Html.Sat.decorated _ _ (Html.Sat.text _ _)
  · exact Html.Sat.text _ _

private theorem setupView_sat (m : Model) : Html.Sat (Target m) (setupView m) := by
  unfold setupView
  apply Html.Sat.screen
  · intro _ h; simp at h
  · intro _ h; simp at h
  · intro c1 hc1
    simp only [List.mem_singleton] at hc1
    subst hc1
    apply Html.Sat.list
    intro sec hsec
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hsec
    rcases hsec with rfl | rfl
    · apply Html.Sat.section
      intro item hitem
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hitem
      rcases hitem with rfl | rfl | rfl | rfl | rfl | rfl
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · apply Html.Sat.button
        intro msg hmsg
        by_cases hp : (m.phase == .idle) = true
        · simp [hp] at hmsg
          subst hmsg
          simpa [Target] using hp
        · simp [hp] at hmsg
    · apply Html.Sat.section
      intro item hitem
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hitem
      rcases hitem with rfl | rfl
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _

private theorem vaultView_sat (m : Model) : Html.Sat (Target m) (vaultView m) := by
  unfold vaultView
  apply Html.Sat.screen
  · intro _ h; simp at h
  · intro _ h; simp at h
  · intro c1 hc1
    simp only [List.mem_singleton] at hc1
    subst hc1
    apply Html.Sat.list
    intro sec hsec
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hsec
    rcases hsec with rfl | rfl | rfl | rfl
    · apply Html.Sat.section
      intro item hitem
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hitem
      rcases hitem with rfl | rfl | rfl | rfl
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _
    · apply Html.Sat.section
      intro item hitem
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hitem
      rcases hitem with rfl | rfl | rfl | rfl
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · exact Html.Sat.input _ _ _ _ _ _ (fun _ => trivial) (fun _ h => by simp at h)
      · apply Html.Sat.button
        intro msg hmsg
        by_cases hc : (m.configured && m.phase == .idle) = true
        · simp [hc] at hmsg
          subst hmsg
          simp [Bool.and_eq_true] at hc
          exact hc
        · simp [hc] at hmsg
    · apply Html.Sat.section
      intro item hitem
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hitem
      rcases hitem with rfl | rfl | rfl
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _
      · exact Html.Sat.labeled _ _
    · apply Html.Sat.section
      intro item hitem
      by_cases hemp : m.history.isEmpty = true
      · simp [hemp] at hitem
        subst hitem
        exact Html.Sat.text _ _
      · simp [hemp] at hitem
        rcases hitem with ⟨e, _, rfl⟩
        exact auditRow_sat (Target m) e

theorem view_sat (m : Model) (_ : Inv m) : Html.Sat (Target m) (view m) := by
  unfold view
  by_cases hc : m.configured = true
  · simp [hc]; exact vaultView_sat m
  · simp [hc]; exact setupView_sat m

def spec : Spec pureApp where
  Inv := Inv
  Target := Target
  init_inv := init_inv
  update_inv := update_inv
  view_sat := view_sat

def cmdSpec : CmdSpec cmdApp where
  Inv := Inv
  Target := Target
  init_inv := init_inv
  update_inv := update_inv
  view_sat := view_sat

theorem cmds_cosignApprove_iff {msg : Msg} {m : Model} {req : VouchCore.Request} :
    Cmd.cosignApprove req ∈ cmds msg m ↔
      msg = .host .biometricSucceeded ∧
      m.phase = .awaitingBiometric req ∧
      m.configured = true := by
  cases msg with
  | createVault =>
    unfold cmds
    by_cases hp : (m.phase == .idle) = true <;> simp [hp]
  | requestBiometricApproval =>
    unfold cmds
    by_cases hc : (m.configured && m.phase == .idle) = true <;> simp [hc]
  | host hmsg =>
    cases hmsg with
    | biometricSucceeded =>
      unfold cmds
      cases hph : m.phase with
      | awaitingBiometric pending =>
        by_cases hcfg : m.configured = true
        · simp [hph, hcfg, eq_comm]
        · simp [hph, hcfg]
      | _ => simp [hph]
    | _ => simp [cmds]
  | _ => simp [cmds]

-- #region app_trace_theorem
/-- Over any interleaving of user events and host answers, every reachable UI session satisfies `Inv`. -/
theorem reachable_inv (inputs : List (Input Host)) :
    Inv (cmdApp.reach inputs).model :=
  cmdSpec.reachable_inv inputs

/-- Every spend recorded as approved in any reachable UI session obeys all four Vouch caps. -/
theorem reachable_spends_safe (inputs : List (Input Host)) :
    let m := (cmdApp.reach inputs).model
    Safe m.limits m.approvedSpends :=
  (reachable_inv inputs).safe

/-- No user tap, typed input, or host failure can ever emit `Cmd.cosignApprove req`: a spend command
leaves the app *only* upon `Input.host .biometricSucceeded` for that exact pending request. -/
theorem cosigner_cmd_requires_biometric (inputs : List (Input Host)) (k : Nat)
    (st : Step Model Msg Cmd Host) (hst : (cmdApp.traceFrom inputs)[k]? = some st)
    (req : VouchCore.Request) (hcmd : Cmd.cosignApprove req ∈ st.cmds) :
    st.input = .host .biometricSucceeded ∧
    st.before.model.configured = true ∧
    st.before.model.phase = .awaitingBiometric req ∧
    (st.before.step cmdApp st.input).1.model.biometricVerified = true := by
  obtain ⟨_, _, _, hcmds⟩ := cmdSpec.trace_origin inputs k st hst
  rcases hcmds with hempty | ⟨msg, hceq, horigin⟩
  · simp [hempty] at hcmd
  · rw [hceq] at hcmd
    obtain ⟨rfl, hphase, hcfg⟩ := cmds_cosignApprove_iff.mp hcmd
    rcases horigin with ⟨_, _, _, htarget⟩ | ⟨h, hinp, hmsgEq⟩
    · simp [cmdSpec, Target] at htarget
    · cases hmsgEq
      refine ⟨hinp, hcfg, hphase, ?_⟩
      rw [hinp]
      simp [Session.step, Session.apply, cmdApp, update, hphase, hcfg]
-- #endregion app_trace_theorem

end VouchApp
