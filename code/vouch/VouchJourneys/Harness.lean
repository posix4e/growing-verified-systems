import Std.Async.TCP
import LeanNative.Journey
import LeanNative.Journey.English
import VouchCore.Wire

/-! # VouchJourneys.Harness: one real `vouch-cosigner` shared by the whole run

Spawns the real `vouch-cosigner` binary on `127.0.0.1:0` the first time a journey launches the app, waits until
it answers a framed `VouchCore.WireReq.ping` with `WireResp.pong`, and keeps that one process for every journey
in the run. `stopCosigner` kills it mid-journey (the offline co-signer
step); `cleanupCosigner` reaps it whenever the run ends, passed or not. -/

namespace VouchJourneys
open Std.Async LeanNative LeanNative.Journey LeanNative.Journey.English VouchCore

structure RunningCosigner where
  port : UInt16
  stop : IO Unit

initialize sharedCosigner : IO.Ref (Option RunningCosigner) ← IO.mkRef none

private def awaitOp (op : IO (IO.Promise (Except IO.Error α))) (timeoutMs : Nat := 3000) : IO α := do
  let done := (← op).result?
  let deadline := (← IO.monoMsNow) + timeoutMs
  let mut pause : UInt32 := 1
  while !(← IO.hasFinished done) do
    if (← IO.monoMsNow) ≥ deadline then
      throw (IO.userError "cosigner harness socket timed out")
    IO.sleep pause
    pause := if pause * 2 ≤ 20 then pause * 2 else 20
  match ← IO.wait done with
  | some r => IO.ofExcept r
  | none => throw (IO.userError "cosigner harness promise dropped")

private partial def recvFrame (sock : TCP.Socket.Client) (buf : ByteArray) : IO ByteArray := do
  match unframePacket buf with
  | .error e => throw (IO.userError e)
  | .ok (some (payload, _)) => return payload
  | .ok none =>
    match ← awaitOp (sock.native.recv? 4096) with
    | some chunk =>
      if chunk.size == 0 then throw (IO.userError "EOF")
      recvFrame sock (buf ++ chunk)
    | none => throw (IO.userError "EOF")

def pingCosigner (port : UInt16) : IO Bool := do
  try
    let sock ← TCP.Socket.Client.mk
    awaitOp (sock.native.connect (.v4 { addr := Std.Net.IPv4Addr.ofParts 127 0 0 1, port := port })) 1000
    awaitOp (sock.native.send #[framePacket (encodeReq .ping)]) 1000
    let reply ← recvFrame sock .empty
    try awaitOp (sock.native.shutdown) 300 catch _ => pure ()
    return decodeResp reply == some .pong
  catch _ =>
    return false

def findCosignerBinary : IO System.FilePath := do
  let app ← IO.appPath
  if let some dir := app.parent then
    let sibling := dir / "vouch-cosigner"
    if ← sibling.pathExists then
      return sibling
  let localBin : System.FilePath := ".lake/build/bin/vouch-cosigner"
  if ← localBin.pathExists then
    return localBin
  throw (IO.userError "vouch-cosigner binary not found next to journey executable or in .lake/build/bin/")

def spawnCosigner : IO RunningCosigner := do
  let bin ← findCosignerBinary
  let portFile : System.FilePath := s!"/tmp/vouch-cosigner-{← IO.monoMsNow}-{← IO.rand 0 999999999}.port"
  try IO.FS.removeFile portFile catch _ => pure ()
  let child ← IO.Process.spawn
    { cmd := bin.toString
    , args := #["--port", "0", "--port-file", portFile.toString]
    , stdout := .null
    , stderr := .null }
  let stopped ← IO.mkRef false
  let stop : IO Unit := do
    unless ← stopped.get do
      stopped.set true
      try child.kill catch _ => pure ()
      try discard <| child.wait catch _ => pure ()
      try IO.FS.removeFile portFile catch _ => pure ()
  try
    let deadline := (← IO.monoMsNow) + 5000
    let mut port? : Option UInt16 := none
    while port?.isNone do
      if ← portFile.pathExists then
        let txt := (← IO.FS.readFile portFile).trimAscii.toString
        if let some p := txt.toNat? then
          if p > 0 && p ≤ 65535 then
            port? := some p.toUInt16
      if port?.isNone then
        if (← IO.monoMsNow) ≥ deadline then
          throw (IO.userError "vouch-cosigner did not write port file within 5 s")
        IO.sleep 15
    try IO.FS.removeFile portFile catch _ => pure ()
    let port := port?.getD 0
    let mut ready := false
    while !ready do
      if ← pingCosigner port then
        ready := true
      else
        if (← IO.monoMsNow) ≥ deadline then
          throw (IO.userError s!"vouch-cosigner on 127.0.0.1:{port} did not answer ping within 5 s")
        IO.sleep 15
    return { port := port, stop := stop }
  catch e =>
    stop
    throw e

/-- The run's one `vouch-cosigner`, spawned on first use. -/
def cosigner : IO RunningCosigner := do
  match ← sharedCosigner.get with
  | some cs => return cs
  | none =>
    let cs ← spawnCosigner
    sharedCosigner.set (some cs)
    return cs

/-- Reaps the run's `vouch-cosigner`, if one is running. -/
def cleanupCosigner : IO Unit := do
  if let some cs ← sharedCosigner.get then
    sharedCosigner.set none
    cs.stop

/-- Launches `VouchApp` pointed at the run's `vouch-cosigner`. The Simulator's passcode prompt is one no journey
can answer, so `VOUCH_SIM_E2E_AUTH=1` has the app answer `auth` itself. -/
def launchVouch : UI Unit := do
  let cs ← cosigner
  launchEnv [("VOUCH_COSIGNER_PORT", s!"{cs.port}"), ("VOUCH_SIM_E2E_AUTH", "1")]

/-- Kills the run's `vouch-cosigner` mid-journey: the app's next call finds nobody listening. -/
def stopCosigner : UI Unit := do
  recordAction "stopCosigner"
  cleanupCosigner

/-- Scrolls the vault screen back to its budget rows, so the next checkpoint shows them. -/
def showTop : UI Unit := do
  recordAction "showTop"
  unless ← scrollTo (.labeled "Window spend") do failure "the budget rows cannot be scrolled into view"

end VouchJourneys
