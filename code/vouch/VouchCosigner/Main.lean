import Std.Async.TCP
import Std.Sync.Mutex
import VouchCore.Wire

/-! # VouchCosigner: Thin localhost TCP server wrapping `VouchCore.handleBytes`

This executable is intentionally boring: ~90 lines of localhost TCP framing around the pure
`VouchCore.handleBytes : CosignerState → ByteArray → CosignerState × ByteArray` state transition.
In Part III, this entire file is deleted when `VouchCore` boots directly on `silo-os` over vsock. -/

namespace VouchCosigner
open Std.Async VouchCore

def awaitPromise (op : IO (IO.Promise (Except IO.Error α))) (timeoutMs : Nat := 15000) : IO α := do
  let done := (← op).result?
  let deadline := (← IO.monoMsNow) + timeoutMs
  let mut pause : UInt32 := 1
  while !(← IO.hasFinished done) do
    if (← IO.monoMsNow) ≥ deadline then
      throw (IO.userError "vouch-cosigner: socket operation timed out")
    IO.sleep pause
    pause := if pause * 2 ≤ 25 then pause * 2 else 25
  match ← IO.wait done with
  | some r => IO.ofExcept r
  | none => throw (IO.userError "vouch-cosigner: socket promise dropped")

partial def readFrame (client : TCP.Socket.Client) (buf : ByteArray) :
    IO (Option (ByteArray × ByteArray)) := do
  match unframePacket buf with
  | .error err => throw (IO.userError err)
  | .ok (some pair) => return some pair
  | .ok none =>
    match ← awaitPromise (client.native.recv? 65536) with
    | some chunk =>
      if chunk.size == 0 then return none
      readFrame client (buf ++ chunk)
    | none => return none

-- #region cosigner_main
/-- Serve framed `VouchCore` requests on one TCP connection; every decision is `handleBytes`. -/
partial def serveClient (state : Std.Mutex CosignerState) (client : TCP.Socket.Client)
    (pending : ByteArray := .empty) : IO Unit := do
  match ← readFrame client pending with
  | none => pure ()
  | some (reqBytes, rest) =>
    let respBytes ← state.atomically do
      let st ← get
      let (st', out) := handleBytes st reqBytes
      set st'
      return out
    awaitPromise (client.native.send #[framePacket respBytes])
    serveClient state client rest
-- #endregion cosigner_main

private def parseOpt (args : List String) (flag : String) : Option String :=
  match args.dropWhile (· != flag) with
  | _ :: v :: _ => some v
  | _ => none

partial def acceptLoop (server : TCP.Socket.Server) (state : Std.Mutex CosignerState) : IO Unit := do
  if let some client ← server.tryAccept then
    discard <| IO.asTask (prio := .dedicated) do
      try
        serveClient state client
      catch _ =>
        pure ()
      try awaitPromise (client.native.shutdown) 1000 catch _ => pure ()
  else
    IO.sleep 10
  acceptLoop server state

end VouchCosigner

def main (args : List String) : IO UInt32 := do
  let portNat := ((VouchCosigner.parseOpt args "--port").bind String.toNat?).getD 0
  let portFile? := VouchCosigner.parseOpt args "--port-file"
  let server ← Std.Async.TCP.Socket.Server.mk
  server.bind (.v4 { addr := Std.Net.IPv4Addr.ofParts 127 0 0 1, port := portNat.toUInt16 })
  server.listen 32
  let boundPort := (← server.getSockName).port
  if let some pf := portFile? then
    let tmp := pf ++ ".tmp"
    IO.FS.writeFile tmp s!"{boundPort}\n"
    IO.FS.rename tmp pf
  let out ← IO.getStdout
  out.putStrLn s!"vouch-cosigner listening on 127.0.0.1:{boundPort}"
  out.flush
  let state ← Std.Mutex.new ({} : VouchCore.CosignerState)
  VouchCosigner.acceptLoop server state
  return 0
