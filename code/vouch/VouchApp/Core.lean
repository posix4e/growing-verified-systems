import LeanNative.Cmd
import VouchCore.Wire

/-! # VouchApp.Core: Pure Elm architecture for the Vouch iOS/Mac vault app

Contains the pure `Model`, `Msg`, `Cmd`, `Host`, `update`, `cmds`, and visible-English `view`.
Zero `IO`, sockets, or shell JSON appear here, so `VouchApp.Spec` proves session and command-origin
invariants directly over these definitions. -/

namespace VouchApp
open LeanNative VouchCore

-- #region app_model
/-- In-flight phase of an interactive vault operation. -/
inductive ApprovalPhase where
  | idle
  | configuring (vaultName : String) (limits : Limits)
  | awaitingBiometric (req : VouchCore.Request)
  | awaitingCosigner (req : VouchCore.Request)
  deriving Repr, DecidableEq, Inhabited

/-- One entry in the vault's visible audit trail. -/
structure AuditEntry where
  approved : Bool
  summary : String
  detail : String
  deriving Repr, DecidableEq

/-- Pure UI state of the Vouch app. -/
structure Model where
  configured : Bool := false
  keychainSaved : Bool := false
  vaultName : String := ""
  limits : Limits := { maxPerRequest := 100, maxPerWindow := 250, windowBlocks := 10, maxLifetime := 500 }
  localLedger : Ledger := {}
  approvedSpends : List Spend := []
  macKey : List UInt8 := VouchCore.defaultMacKey
  vaultDraft : String := ""
  maxPerRequestDraft : String := ""
  maxPerWindowDraft : String := ""
  windowBlocksDraft : String := ""
  maxLifetimeDraft : String := ""
  recipientDraft : String := ""
  amountDraft : String := ""
  blockDraft : String := ""
  phase : ApprovalPhase := .idle
  biometricVerified : Bool := false
  cosignerStatus : String := "Not connected"
  status : String := "Set spending limits to create vault"
  lastAuthTag : Option String := none
  history : List AuditEntry := []
  deriving Repr, DecidableEq, Inhabited
-- #endregion app_model

-- #region app_messages
/-- Asynchronous host answers from Keychain, Face ID, and the remote co-signer. -/
inductive Host where
  | keychainStored
  | vaultConfigured (vaultName : String) (limits : Limits)
  | biometricSucceeded
  | biometricFailed
  | cosignerApproved (ledger : Ledger) (authTag : Nat)
  | cosignerRefused (reason : Refusal)
  | cosignerOffline
  deriving Repr, DecidableEq

/-- All user and host messages handled by `VouchApp.update`. -/
inductive Msg where
  | setVaultName (s : String)
  | setMaxPerRequest (s : String)
  | setMaxPerWindow (s : String)
  | setWindowBlocks (s : String)
  | setMaxLifetime (s : String)
  | createVault
  | setRecipient (s : String)
  | setAmount (s : String)
  | setBlock (s : String)
  | requestBiometricApproval
  | host (h : Host)
  deriving Repr, DecidableEq

/-- Side-effect commands interpreted by `VouchApp.perform`. -/
inductive Cmd where
  | configureVault (vaultName : String) (limits : Limits)
  | authenticate (req : VouchCore.Request)
  | cosignApprove (req : VouchCore.Request)
  deriving Repr, DecidableEq
-- #endregion app_messages

/-- Parse an optional natural-number draft field: blank uses `fallback`, while any non-blank
unparseable text (such as `"1,000"` or `"abc"`) returns `none` instead of falling back silently. -/
def parseDraftNat (s : String) (fallback : Nat) : Option Nat :=
  let trimmed := s.trimAscii.toString
  if trimmed.isEmpty then some fallback else trimmed.toNat?

def draftVaultName (m : Model) : String :=
  let trimmed := m.vaultDraft.trimAscii.toString
  if trimmed.isEmpty then "Alice Vault" else trimmed

def parseDraftLimits (m : Model) : Option Limits := do
  let maxPerRequest ← parseDraftNat m.maxPerRequestDraft 100
  let maxPerWindow ← parseDraftNat m.maxPerWindowDraft 250
  let windowBlocks ← parseDraftNat m.windowBlocksDraft 10
  let maxLifetime ← parseDraftNat m.maxLifetimeDraft 500
  pure { maxPerRequest, maxPerWindow, windowBlocks, maxLifetime }

def parseDraftRequest (m : Model) : Option VouchCore.Request := do
  let amount ← parseDraftNat m.amountDraft 0
  let block ← parseDraftNat m.blockDraft 0
  let recipient := m.recipientDraft.trimAscii.toString
  pure { amount, block, recipient := if recipient.isEmpty then "unspecified" else recipient }

-- #region app_update
def update : Msg → Model → Model
  | .setVaultName s, m => { m with vaultDraft := s }
  | .setMaxPerRequest s, m => { m with maxPerRequestDraft := s }
  | .setMaxPerWindow s, m => { m with maxPerWindowDraft := s }
  | .setWindowBlocks s, m => { m with windowBlocksDraft := s }
  | .setMaxLifetime s, m => { m with maxLifetimeDraft := s }
  | .createVault, m =>
    if m.phase == .idle then
      match parseDraftLimits m with
      | some lim =>
        let name := draftVaultName m
        { m with
          phase := .configuring name lim
          biometricVerified := false
          status := "Connecting to co-signer…" }
      | none =>
        { m with status := "Invalid spending limit: enter whole numbers only" }
    else m
  | .setRecipient s, m => { m with recipientDraft := s }
  | .setAmount s, m => { m with amountDraft := s }
  | .setBlock s, m => { m with blockDraft := s }
  | .requestBiometricApproval, m =>
    if m.configured && m.phase == .idle then
      match parseDraftRequest m with
      | some req =>
        { m with
          phase := .awaitingBiometric req
          biometricVerified := false
          status := "Waiting for Face ID…" }
      | none =>
        { m with status := "Invalid spend input: enter whole numbers only" }
    else m
  | .host .keychainStored, m =>
    { m with keychainSaved := true }
  | .host (.vaultConfigured name lim), m =>
    match m.phase with
    | .configuring expectedName expectedLim =>
      if name == expectedName && lim == expectedLim then
        { m with
          configured := true
          vaultName := name
          limits := lim
          localLedger := {}
          approvedSpends := []
          history := []
          lastAuthTag := none
          phase := .idle
          biometricVerified := false
          cosignerStatus := "Connected"
          status := s!"Vault {name} ready" }
      else m
    | _ => m
  | .host .biometricSucceeded, m =>
    match m.phase with
    | .awaitingBiometric req =>
      if m.configured then
        { m with
          phase := .awaitingCosigner req
          biometricVerified := true
          status := "Co-signing request…" }
      else
        { m with phase := .idle, biometricVerified := false }
    | _ => m
  | .host .biometricFailed, m =>
    match m.phase with
    | .awaitingBiometric _ =>
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        status := "Face ID cancelled" }
    | _ => m
  | .host (.cosignerApproved remoteLedger authTag), m =>
    match m.phase with
    | .awaitingCosigner req =>
      if m.configured && m.biometricVerified then
        match VouchCore.step m.limits m.localLedger req with
        | .approved expectedLedger =>
          if remoteLedger == expectedLedger then
            let expectedTag := signApproval m.macKey m.vaultName m.limits req expectedLedger
            if authTag == expectedTag then
              let fullTag := formatAuthTag authTag
              let shortTag := String.ofList (fullTag.toList.take 12)
              let entry : AuditEntry :=
                { approved := true
                , summary := s!"Approved {req.amount} sats to {req.recipient}"
                , detail := s!"Block {req.block} · {shortTag}" }
              { m with
                localLedger := expectedLedger
                approvedSpends := m.approvedSpends ++ [⟨req.block, req.amount⟩]
                recipientDraft := ""
                amountDraft := ""
                blockDraft := ""
                lastAuthTag := some fullTag
                phase := .idle
                biometricVerified := false
                cosignerStatus := s!"Co-signed ({shortTag})"
                status := s!"Approved {req.amount} sats to {req.recipient}"
                history := entry :: m.history }
            else
              { m with
                phase := .idle
                biometricVerified := false
                cosignerStatus := "MAC mismatch"
                status := "Security alert: co-signer MAC verification failed" }
          else
            { m with
              phase := .idle
              biometricVerified := false
              cosignerStatus := "Ledger mismatch"
              status := "Security alert: co-signer ledger mismatch" }
        | .refused _ =>
          { m with
            phase := .idle
            biometricVerified := false
            cosignerStatus := "Policy mismatch"
            status := "Security alert: co-signer violated vault policy" }
      else
        { m with phase := .idle, biometricVerified := false }
    | _ => m
  | .host (.cosignerRefused reason), m =>
    match m.phase with
    | .awaitingCosigner req =>
      let label := VouchCore.Refusal.describe reason
      let entry : AuditEntry :=
        { approved := false
        , summary := label
        , detail := s!"Block {req.block} · {req.amount} sats to {req.recipient}" }
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        cosignerStatus := "Connected"
        status := label
        history := entry :: m.history }
    | _ => m
  | .host .cosignerOffline, m =>
    match m.phase with
    | .configuring _ _ | .awaitingCosigner _ =>
      { m with
        recipientDraft := ""
        amountDraft := ""
        blockDraft := ""
        phase := .idle
        biometricVerified := false
        cosignerStatus := "Unreachable"
        status := "Co-signer unreachable" }
    | _ => m

/-- Commands requested from a pre-state `m`. Notice `.cosignApprove` is emitted exclusively when
`Host.biometricSucceeded` arrives while `req` is in `.awaitingBiometric`. -/
def cmds : Msg → Model → List Cmd
  | .createVault, m =>
    if m.phase == .idle then
      match parseDraftLimits m with
      | some lim => [.configureVault (draftVaultName m) lim]
      | none => []
    else []
  | .requestBiometricApproval, m =>
    if m.configured && m.phase == .idle then
      match parseDraftRequest m with
      | some req => [.authenticate req]
      | none => []
    else []
  | .host .biometricSucceeded, m =>
    match m.phase with
    | .awaitingBiometric req =>
      if m.configured then [.cosignApprove req] else []
    | _ => []
  | _, _ => []
-- #endregion app_update

-- #region app_view
def auditRow (e : AuditEntry) : Html Msg :=
  let rowTone : Tone := if e.approved then .positive else .negative
  .col
    [ (Html.text e.summary .subheadline).tone rowTone
    , .text e.detail .caption ]

def setupView (m : Model) : Html Msg :=
  let canCreate : Option Msg := if m.phase == .idle then some .createVault else none
  .screen "Vouch" none
    [ .list
      [ .section "Create Vault" "Split spending authority with a policy-enforced co-signer."
          [ .input .plain "Vault name" "e.g. Alice Treasury" m.vaultDraft Msg.setVaultName none
          , .input .number "Max per spend" "e.g. 100" m.maxPerRequestDraft Msg.setMaxPerRequest none
          , .input .number "Window cap" "e.g. 250" m.maxPerWindowDraft Msg.setMaxPerWindow none
          , .input .number "Window blocks" "e.g. 10" m.windowBlocksDraft Msg.setWindowBlocks none
          , .input .number "Lifetime cap" "e.g. 500" m.maxLifetimeDraft Msg.setMaxLifetime none
          , .button "Create vault" .primary canCreate ]
      , .section "Co-Signer Connection" "Every approval is checked and MAC-tagged by the co-signer."
          [ .labeled "Co-signer" m.cosignerStatus
          , .labeled "Status" m.status ] ] ]

def vaultView (m : Model) : Html Msg :=
  let winUsed := VouchCore.windowSpent m.limits m.localLedger m.localLedger.lastBlock
  let canApprove : Option Msg :=
    if m.configured && m.phase == .idle then some .requestBiometricApproval else none
  let historyNodes : List (Html Msg) :=
    if m.history.isEmpty then
      [.text "No spend decisions yet" .caption]
    else
      m.history.map auditRow
  .screen m.vaultName none
    [ .list
      [ .section "Vault Budget"
          s!"Per-spend cap: {m.limits.maxPerRequest} sats · Rolling window: {m.limits.windowBlocks} blocks"
          [ .labeled "Window spend" s!"{winUsed} of {m.limits.maxPerWindow}"
          , .labeled "Lifetime spend" s!"{m.localLedger.lifetimeSpent} of {m.limits.maxLifetime}"
          , .labeled "Last block" (toString m.localLedger.lastBlock)
          , .labeled "Approved spends" (toString m.approvedSpends.length) ]
      , .section "Request Spend" "Face ID is required on device before the co-signer is contacted."
          [ .input .plain "Recipient" "e.g. bc1q-bob" m.recipientDraft Msg.setRecipient none
          , .input .number "Amount" "e.g. 60" m.amountDraft Msg.setAmount none
          , .input .number "Block height" "e.g. 100" m.blockDraft Msg.setBlock none
          , .button "Approve with Face ID" .primary canApprove ]
      , .section "Co-Signer & Status" ""
          [ .labeled "Co-signer" m.cosignerStatus
          , .labeled "Status" m.status
          , .labeled "Owner key" (if m.keychainSaved then "Stored in Keychain" else "Pending Keychain") ]
      , .section "Audit Trail" "Newest decision first; refusals never move the ledger."
          historyNodes ] ]

def view (m : Model) : Html Msg :=
  if m.configured then vaultView m else setupView m
-- #endregion app_view

def pureApp : LeanNative.App Model Msg :=
  { init := {}, update := update, view := view }

def cmdApp : LeanNative.CmdApp Model Msg Cmd Host :=
  { init := {}, update := update, view := view, cmds := cmds, host := Msg.host }

end VouchApp
