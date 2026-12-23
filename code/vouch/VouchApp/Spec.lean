import LeanNative.Spec
import LeanNative.Proofs.Spec
import LeanNative.Proofs.Cmd
import VouchCore.Proofs
import VouchCore.WireProofs
import VouchApp.Core

/-! # VouchApp.Spec: Machine-checked UI session, command-origin & coupled invariants

Proves `LeanNative.Spec VouchApp.pureApp` and `LeanNative.CmdSpec VouchApp.cmdApp`, deriving
properties over every reachable UI trace (even under arbitrary host/network answers):

1. **View handler soundness (`view_sat`):** No UI control in any view can forge a `.host` message,
   and `"Approve with Face ID"` can only dispatch when the vault is configured and idle.
2. **Command-origin gating (`cosigner_cmd_requires_biometric`):** Over any trace of user events
   and host answers, `Cmd.cosignApprove req` is emitted *only* on `Input.host .biometricSucceeded`
   when `req` was waiting in `.awaitingBiometric req` on a configured vault. (Whether Face ID
   actually ran on device belongs to the unproved `VouchApp.perform` host boundary.)
3. **Reachable UI ledger safety (`reachable_spends_safe`):** Every reachable UI session's own
   `approvedSpends` list satisfies `VouchCore.Safe m.limits m.approvedSpends`.
4. **Coupled (UI, co-signer) safety (`coupled_spends_safe`):** Over any interleaving of UI inputs,
   arbitrary external wire frames, and wire round-trips between `VouchApp` and `VouchCore.handleBytes`,
   both the UI's recorded spends and the co-signer's actually approved wire spends obey `Safe`. -/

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
    · simp only [hp, ↓reduceIte]
      cases hlim : parseDraftLimits m with
      | none => exact ⟨h.authGate, h.tracks, h.safe⟩
      | some lim => exact ⟨rfl, h.tracks, h.safe⟩
    · simp [hp]
      exact h
  | requestBiometricApproval =>
    unfold update
    by_cases hc : (m.configured && m.phase == .idle) = true
    · have hcfg : m.configured = true := by
        simp [Bool.and_eq_true] at hc
        exact hc.1
      simp only [hc, ↓reduceIte]
      cases hreq : parseDraftRequest m with
      | none => exact ⟨h.authGate, h.tracks, h.safe⟩
      | some req => exact ⟨⟨rfl, hcfg⟩, h.tracks, h.safe⟩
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
              by_cases htag : (authTag == signApproval m.macKey m.vaultName m.limits req expectedLedger) = true
              · simp only [htag, ↓reduceIte]
                obtain ⟨ht', hs'⟩ := Vouch.step_approved_safe h.tracks h.safe hstep
                exact ⟨rfl, ht', hs'⟩
              · simp [htag]
                exact ⟨rfl, h.tracks, h.safe⟩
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
    by_cases hp : (m.phase == .idle) = true
    · cases hlim : parseDraftLimits m <;> simp [hp, hlim]
    · simp [hp]
  | requestBiometricApproval =>
    unfold cmds
    by_cases hc : (m.configured && m.phase == .idle) = true
    · cases hreq : parseDraftRequest m <;> simp [hc, hreq]
    · simp [hc]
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

/-- Every spend recorded as approved in any reachable UI session obeys all four Vouch caps.
Note: this bounds the UI's own locally verified `approvedSpends` list; the co-signer's own
approvals are bounded independently by `VouchCore.bytes_approvals_safe` and `coupled_spends_safe`. -/
theorem reachable_spends_safe (inputs : List (Input Host)) :
    let m := (cmdApp.reach inputs).model
    Safe m.limits m.approvedSpends :=
  (reachable_inv inputs).safe

/-- No user tap, typed input, or host failure can ever emit `Cmd.cosignApprove req`: a spend
command leaves the pure UI model *only* upon `Input.host .biometricSucceeded` while the vault is
configured and waiting in `.awaitingBiometric req`. (Whether real Face ID produced that host
message lives in the unproved `VouchApp.perform` host boundary.) -/
theorem cosigner_cmd_requires_biometric (inputs : List (Input Host)) (k : Nat)
    (st : Step Model Msg Cmd Host) (hst : (cmdApp.traceFrom inputs)[k]? = some st)
    (req : VouchCore.Request) (hcmd : Cmd.cosignApprove req ∈ st.cmds) :
    st.input = .host .biometricSucceeded ∧
    st.before.model.configured = true ∧
    st.before.model.phase = .awaitingBiometric req := by
  obtain ⟨_, _, _, hcmds⟩ := cmdSpec.trace_origin inputs k st hst
  rcases hcmds with hempty | ⟨msg, hceq, horigin⟩
  · simp [hempty] at hcmd
  · rw [hceq] at hcmd
    obtain ⟨rfl, hphase, hcfg⟩ := cmds_cosignApprove_iff.mp hcmd
    rcases horigin with ⟨_, _, _, htarget⟩ | ⟨h, hinp, hmsgEq⟩
    · simp [cmdSpec, Target] at htarget
    · cases hmsgEq
      exact ⟨hinp, hcfg, hphase⟩
-- #endregion app_trace_theorem

/-! ## Coupled (UI, co-signer) trace safety -/

/-- One event in a coupled `(VouchApp, VouchCore)` system: an arbitrary UI/host input, an
arbitrary external raw wire frame hitting the co-signer, or a wire round-trip from the UI to
the co-signer (which may deliver the reply or drop it on timeout). -/
inductive CoupledEvent where
  | uiInput (inp : Input Host)
  | wireFrame (raw : ByteArray)
  | deliverConfigure (vaultName : String) (limits : Limits) (delivered : Bool)
  | deliverApprove (req : VouchCore.Request) (delivered : Bool)

/-- Extract the wire frame sent to the co-signer by a coupled event, if any. -/
def CoupledEvent.toFrame? : CoupledEvent → Option ByteArray
  | .uiInput _ => none
  | .wireFrame raw => some raw
  | .deliverConfigure name lim _ => some (VouchCore.encodeReq (.configure name lim))
  | .deliverApprove req _ => some (VouchCore.encodeReq (.approve req))

/-- Execute one coupled event on the `(UI session, co-signer state)` pair. -/
def coupledStep (st : Session Model Msg × CosignerState) (ev : CoupledEvent) :
    Session Model Msg × CosignerState :=
  let (sess, cs) := st
  match ev with
  | .uiInput inp => ((sess.step cmdApp inp).1, cs)
  | .wireFrame raw => (sess, (VouchCore.handleBytes cs raw).1)
  | .deliverConfigure name lim delivered =>
    let (cs', out) := VouchCore.handleBytes cs (VouchCore.encodeReq (.configure name lim))
    if delivered then
      let hostMsg :=
        match VouchCore.decodeResp out with
        | some (.state true cn cl _) => Host.vaultConfigured cn cl
        | _ => Host.cosignerOffline
      ((sess.step cmdApp (.host hostMsg)).1, cs')
    else
      ((sess.step cmdApp (.host .cosignerOffline)).1, cs')
  | .deliverApprove req delivered =>
    let (cs', out) := VouchCore.handleBytes cs (VouchCore.encodeReq (.approve req))
    if delivered then
      let hostMsg :=
        match VouchCore.decodeResp out with
        | some (.approved l tag) => Host.cosignerApproved l tag
        | some (.refused why _) => Host.cosignerRefused why
        | _ => Host.cosignerOffline
      ((sess.step cmdApp (.host hostMsg)).1, cs')
    else
      ((sess.step cmdApp (.host .cosignerOffline)).1, cs')

/-- Run a sequence of coupled events from an initial `(UI, co-signer)` state. -/
def runCoupled (st : Session Model Msg × CosignerState) :
    List CoupledEvent → Session Model Msg × CosignerState
  | [] => st
  | ev :: rest => runCoupled (coupledStep st ev) rest

/-- Every coupled event preserves the UI session invariant `Inv`. -/
private theorem coupledStep_ui_inv (sess : Session Model Msg) (cs : CosignerState)
    (ev : CoupledEvent) (h : Inv sess.model) :
    Inv (coupledStep (sess, cs) ev).1.model := by
  have step_inv : ∀ (inp : Input Host), Inv (sess.step cmdApp inp).1.model := by
    intro inp
    cases inp with
    | event r =>
      unfold Session.step Session.handle
      by_cases hseq : r.seq ≠ sess.seq
      · simp [hseq, h]
      · simp only [hseq, ↓reduceIte]
        cases hat : sess.lastView.at? r.path with
        | none => simp [h]
        | some node =>
          cases hh : node.handle r.event with
          | none => simp [hh, h]
          | some msg =>
            simp only [hh]
            exact update_inv msg sess.model h
    | host hmsg =>
      exact update_inv (.host hmsg) sess.model h
  cases ev with
  | uiInput inp => exact step_inv inp
  | wireFrame _ => exact h
  | deliverConfigure name lim delivered =>
    dsimp [coupledStep]
    by_cases hd : delivered = true
    · simp only [hd, ↓reduceIte]; exact step_inv _
    · simp only [hd, Bool.false_eq_true, ↓reduceIte]; exact step_inv _
  | deliverApprove req delivered =>
    dsimp [coupledStep]
    by_cases hd : delivered = true
    · simp only [hd, ↓reduceIte]; exact step_inv _
    · simp only [hd, Bool.false_eq_true, ↓reduceIte]; exact step_inv _

private theorem runCoupled_ui_inv (evs : List CoupledEvent)
    (st : Session Model Msg × CosignerState) (h : Inv st.1.model) :
    Inv (runCoupled st evs).1.model := by
  induction evs generalizing st with
  | nil => exact h
  | cons ev rest ih => exact ih _ (coupledStep_ui_inv st.1 st.2 ev h)

/-- Over any interleaving of UI inputs, dropped replies, external wire frames, and wire
round-trips between `VouchApp` and `VouchCore.handleBytes`, both sides stay safe:
1. the UI's locally recorded `approvedSpends` obey `Safe` for the UI's configured limits, AND
2. the co-signer's actually approved wire spends obey `Safe` for its first configured limits
   (and equal `[]` if never configured), even when replies are lost or other clients talk to
   the socket. -/
theorem coupled_spends_safe (evs : List CoupledEvent) :
    let finalUI := (runCoupled (Session.start cmdApp.toApp, {}) evs).1.model
    let frames := evs.filterMap CoupledEvent.toFrame?
    Safe finalUI.limits finalUI.approvedSpends ∧
      (match VouchCore.firstConfigured (frames.filterMap VouchCore.decodeReq) with
       | some lim => Safe lim (VouchCore.bytesApprovals {} frames)
       | none => VouchCore.bytesApprovals {} frames = []) := by
  refine ⟨(runCoupled_ui_inv evs (Session.start cmdApp.toApp, {}) init_inv).safe, ?_⟩
  exact VouchCore.bytes_approvals_safe (evs.filterMap CoupledEvent.toFrame?)

end VouchApp
