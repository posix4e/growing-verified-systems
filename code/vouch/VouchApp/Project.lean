import LeanNativeShell.Manifest

/-! # VouchApp.Project: Declarative iOS/Mac Xcode manifest (`lake exe ios-project`)

Lists only `auth`, `build`, and `keychain.*`, with `0` Swift sources (`check-no-swift`). -/

open LeanNativeShell

-- #region app_manifest
def manifest : Manifest where
  name := "Vouch"
  displayName := "Vouch"
  bundleId := "com.growingverified.vouch"
  uses := ["auth", "build", "keychain.*"]
  usage := [
    ("NSFaceIDUsageDescription", "Approve vault spend requests with Face ID before contacting the co-signer.")
  ]
  uiTests := some { sources := [] }

def main (args : List String) : IO UInt32 := manifest.main args
-- #endregion app_manifest
