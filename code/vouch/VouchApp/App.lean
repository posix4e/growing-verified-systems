import Std.Async.TCP
import LeanNative.Native
import LeanNative.Native.Client.Auth
import LeanNative.Native.Client.Keychain
import VouchApp.Core

/-! # VouchApp.App: Native shell wiring (`auth`, `keychain.*`, and `VouchCore.Wire` over TCP)

Connects the pure `VouchApp.Core` state machine to the `LeanNative` UIKit shell and the external
`vouch-cosigner` process over `127.0.0.1:<VOUCH_COSIGNER_PORT>`. -/

namespace VouchApp
open Lean LeanNative LeanNative.Native Std.Async VouchCore

instance : ToJson Cmd where
  toJson
    | .configureVault name lim =>
      Json.mkObj
        [ ("cmd", Json.str "configureVault")
        , ("vaultName", Json.str name)
        , ("maxPerRequest", toJson lim.maxPerRequest)
        , ("maxPerWindow", toJson lim.maxPerWindow)
        , ("windowBlocks", toJson lim.windowBlocks)
        , ("maxLifetime", toJson lim.maxLifetime) ]
    | .authenticate req =>
      Json.mkObj
        [ ("cmd", Json.str "authenticate")
        , ("amount", toJson req.amount)
        , ("block", toJson req.block)
        , ("recipient", Json.str req.recipient) ]
    | .cosignApprove req =>
      Json.mkObj
        [ ("cmd", Json.str "cosignApprove")
        , ("amount", toJson req.amount)
        , ("block", toJson req.block)
        , ("recipient", Json.str req.recipient) ]

def vaultKeychainItem : Client.Keychain.Item :=
  { key := "ownerVaultHandle", service := some "com.growingverified.vouch" }

private def awaitPromise (op : IO (IO.Promise (Except IO.Error α))) (timeoutMs : Nat := 5000) : IO α := do
  let done := (← op).result?
  let deadline := (← IO.monoMsNow) + timeoutMs
  let mut pause : UInt32 := 1
  while !(← IO.hasFinished done) do
    if (← IO.monoMsNow) ≥ deadline then
      throw (IO.userError "co-signer socket timed out")
    IO.sleep pause
    pause := if pause * 2 ≤ 25 then pause * 2 else 25
  match ← IO.wait done with
  | some r => IO.ofExcept r
  | none => throw (IO.userError "co-signer socket promise dropped")

partial def recvReplyFrame (sock : TCP.Socket.Client) (buf : ByteArray) : IO ByteArray := do
  match unframePacket buf with
  | .error err => throw (IO.userError err)
  | .ok (some (frame, _)) => return frame
  | .ok none =>
    match ← awaitPromise (sock.native.recv? 65536) with
    | some chunk =>
      if chunk.size == 0 then
        throw (IO.userError "co-signer closed socket before reply")
      recvReplyFrame sock (buf ++ chunk)
    | none => throw (IO.userError "co-signer closed socket")

/-- Send one verified `VouchCore.WireReq` frame to `127.0.0.1:<VOUCH_COSIGNER_PORT>` and decode its `WireResp`. -/
def callCosigner (req : WireReq) : IO (Option WireResp) := do
  let portNat := ((← IO.getEnv "VOUCH_COSIGNER_PORT").bind String.toNat?).getD 44910
  if portNat == 0 || portNat > 65535 then
    return none
  try
    let sock ← TCP.Socket.Client.mk
    awaitPromise (sock.native.connect (.v4 { addr := Std.Net.IPv4Addr.ofParts 127 0 0 1, port := portNat.toUInt16 }))
    let outFrame := framePacket (encodeReq req)
    awaitPromise (sock.native.send #[outFrame])
    let replyBytes ← recvReplyFrame sock .empty
    try awaitPromise (sock.native.shutdown) 500 catch _ => pure ()
    return decodeResp replyBytes
  catch _ =>
    return none

-- #region app_perform
/-- Effect interpreter: runs Face ID (`auth`), Keychain (`keychain.*`), and `VouchCore.Wire` TCP calls. -/
def perform (c : Cmd) (fx : Effects Host) : IO Unit :=
  match c with
  | .configureVault name lim =>
    discard <| IO.asTask (prio := .dedicated) do
      match ← callCosigner (.configure name lim) with
      | some (.state true confirmedName confirmedLim _) =>
        let saved ← (Client.Keychain.setText vaultKeychainItem confirmedName).call fx
        if saved matches .ok () then
          fx.post .keychainStored
        fx.post (.vaultConfigured confirmedName confirmedLim)
      | _ =>
        fx.post .cosignerOffline
  | .authenticate req =>
    discard <| IO.asTask (prio := .dedicated) do
      let prompt := s!"Approve {req.amount} sats to {req.recipient}"
      match ← (Client.Auth.authenticate prompt).call fx with
      | .ok _ => fx.post .biometricSucceeded
      | .error _ => fx.post .biometricFailed
  | .cosignApprove req =>
    discard <| IO.asTask (prio := .dedicated) do
      match ← callCosigner (.approve req) with
      | some (.approved nextLedger authTag) =>
        fx.post (.cosignerApproved nextLedger authTag)
      | some (.refused reason _) =>
        fx.post (.cosignerRefused reason)
      | _ =>
        fx.post .cosignerOffline
-- #endregion app_perform

/-- Whether the native shell reports a `#if DEBUG` build (`{"debug": true}`). -/
def isDebugShell (fx : Effects Host) : IO Bool := do
  let reply ← IO.wait (← fx.ask "build" (Json.mkObj []))
  match reply.getObjValAs? Bool "debug" with
  | .ok true => return true
  | _ => return false

/-- Wrap `fx` so that when `simAuthEnabled` is true AND the shell reports a Debug build
(`"build"` answers `{"debug": true}`), `auth` answers as the Simulator without a passcode.
Release builds (`{"debug": false}`) always forward `auth` to the real host capability. -/
def wrapEffectsForSimWhen (simAuthEnabled : Bool) (fx : Effects Host) : Effects Host :=
  if simAuthEnabled then
    let okAuth := Json.mkObj [("ok", Json.bool true), ("note", Json.str "simulator e2e")]
    { fx with
      cap := fun name args k => do
        if name == "auth" then
          if ← isDebugShell fx then fx.post (k okAuth) else fx.cap name args k
        else
          fx.cap name args k
      ask := fun name args => do
        if name == "auth" then
          if ← isDebugShell fx then return Task.pure okAuth else fx.ask name args
        else
          fx.ask name args }
  else
    fx

/-- On an automated iOS Simulator with no enrolled face (`VOUCH_SIM_E2E_AUTH=1`), answer `auth`
with the shell's simulator-without-passcode response, ONLY when the shell itself reports a Debug
build (`"build"` answers `{"debug": true}`). Release builds always ignore the override. -/
def wrapEffectsForSim (fx : Effects Host) : IO (Effects Host) := do
  return wrapEffectsForSimWhen ((← IO.getEnv "VOUCH_SIM_E2E_AUTH") == some "1") fx

def app : Native.App Model Msg Cmd Host :=
  { toCmdApp := cmdApp
    perform := fun c fx => do perform c (← wrapEffectsForSim fx) }

end VouchApp
