import LeanNative.Journey
import LeanNative.Journey.Wire
import LeanNative.Journey.English
import LeanNative.TagDeriving
import VouchApp.App
import VouchJourneys.Harness

/-! # VouchJourneys: one long English journey against a real `vouch-cosigner` TCP process

The same journey runs headless (`LEANNATIVE_DRIVER=wire`: the app's own `update` and `view`) and on the iOS
Simulator (`framework/native/ci/ui-tests`), against one `vouch-cosigner` the whole run shares. One source gives:
1. the headless run and its `coverage.json` across `Msg`, `Cmd`, and shell capabilities;
2. the living specification (`vouch-journeys --spec <dir>`), committed as `SPEC.md`;
3. the Simulator run with its PNG checkpoints and recording;
4. the evidence audit (`framework/native/ci/journey-qa --backend heuristic`, strict). -/

deriving instance LeanNative.Tag for VouchApp.Host, VouchApp.Msg, VouchApp.Cmd

namespace VouchJourneys
open LeanNative LeanNative.Journey LeanNative.Journey.English

def taggedApp : Native.App VouchApp.Model VouchApp.Msg VouchApp.Cmd VouchApp.Host :=
  VouchApp.mkApp Native.Tagging.derived

-- #region walking_skeleton_journey
def aliceVault : Journey :=
  journey "Alice runs a co-signed vault from her first spend to a lost co-signer"
    "Alice creates a 2-of-2 vault with per-spend, rolling-window and lifetime caps, approves spends behind Face ID with a MAC-tagged co-signature from the live co-signer, meets each policy refusal, sees the rolling window free budget while the lifetime cap holds, and sees the app fail closed when the co-signer process dies."
    (slug := "alice-vault")
  where
    step "Alice creates 'Alice Treasury' with caps '100', '250' per '10' blocks and '300'" do
      launchVouch
      enter "Alice Treasury" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "300" into "Lifetime cap"
      click "Create vault"
      see "Status" is "Vault Alice Treasury ready"
      see "Owner key" is "Stored in Keychain"
      see "Co-signer" is "Connected"
      see "Lifetime spend" is "0 of 300"
      see "Window spend" is "0 of 250"
      checkpoint "01-vault-ready"
        "'Alice Treasury' shows a 'Window spend' cap 'of 250' and a 'Lifetime spend' cap of '300'"

    step "Face ID and the co-signer approve '60' to 'bc1q-bob' at block '100'" do
      enter "bc1q-bob" into "Recipient"
      enter "60" into "Amount"
      enter "100" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "60 of 250"
      see "Lifetime spend" is "60 of 300"
      see "Last block" is "100"
      see "Approved spends" is "1"
      seePrefix "Co-signer" "Co-signed (mac-"
      see "Status" is "Approved 60 sats to bc1q-bob"
      themedCheckpoint "02-first-spend-approved"
        "'Last block' reads '100' and 'Status' reads 'Approved 60 sats to' 'bc1q-bob'"
-- #endregion walking_skeleton_journey

-- #region rolling_window_steps
    step "'100' to 'bc1q-ops' at block '102' fills '160 of 250', and '100' more at block '109' is 'Refused: exceeds rolling window cap'" do
      enter "bc1q-ops" into "Recipient"
      enter "100" into "Amount"
      enter "102" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      enter "bc1q-burst" into "Recipient"
      enter "100" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      see "Lifetime spend" is "160 of 300"
      see "Approved spends" is "2"
      see "Status" is "Refused: exceeds rolling window cap"
      checkpoint "03-window-burst-refused"
        "'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'rolling window cap'"
-- #endregion rolling_window_steps

-- #region policy_bouncer_steps
    step "Amount '0', block '101' after '102', and '101' over the per-spend cap are each turned away, and 'Approved spends' stays '2'" do
      enter "bc1q-zero" into "Recipient"
      enter "0" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: spend amount must be greater than zero"
      enter "bc1q-rewind" into "Recipient"
      enter "20" into "Amount"
      enter "101" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: block height moved backward"
      enter "bc1q-oversize" into "Recipient"
      enter "101" into "Amount"
      enter "109" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "160 of 250"
      see "Lifetime spend" is "160 of 300"
      see "Last block" is "102"
      see "Approved spends" is "2"
      see "Status" is "Refused: exceeds max per spend"
      checkpoint "04-policy-bouncer-refusals"
        "'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'max per spend'"
-- #endregion policy_bouncer_steps

-- #region lifetime_steps
    step "At block '110' the first spend has left the window, so '90' to 'bc1q-rollover' makes '190 of 250'" do
      enter "bc1q-rollover" into "Recipient"
      enter "90" into "Amount"
      enter "110" into "Block height"
      click "Approve with Face ID"
      see "Approved spends" is "3"
      see "Lifetime spend" is "250 of 300"
      see "Window spend" is "190 of 250"
      showTop
      checkpoint "05-window-rollover-approved"
        "'Window spend' reads '190 of 250', 'Lifetime spend' reads '250 of 300' and 'Last block' reads '110'"

    step "At block '130' the window is empty, yet '60' to 'bc1q-drain' is 'Refused: exceeds lifetime vault cap'" do
      enter "bc1q-drain" into "Recipient"
      enter "60" into "Amount"
      enter "130" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "250 of 300"
      see "Last block" is "110"
      see "Approved spends" is "3"
      see "Status" is "Refused: exceeds lifetime vault cap"
      checkpoint "06-lifetime-cap-refused"
        "'Last block' stays '110' and 'Status' reads 'Refused: exceeds' 'lifetime vault cap'"
-- #endregion lifetime_steps

-- #region fault_steps
    step "With the co-signer process stopped, '50' at block '131' fails closed as 'Co-signer unreachable'" do
      stopCosigner
      enter "bc1q-offline" into "Recipient"
      enter "50" into "Amount"
      enter "131" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "250 of 300"
      see "Last block" is "110"
      see "Approved spends" is "3"
      see "Co-signer" is "Unreachable"
      see "Status" is "Co-signer unreachable"
      themedCheckpoint "07-offline-cosigner-fails-closed"
        "'Last block' stays '110', 'Co-signer' reads 'Unreachable' and 'Status' reads 'Co-signer' 'unreachable'"
-- #endregion fault_steps

def allJourneys : List Journey := [aliceVault]

end VouchJourneys

def main (args : List String) : IO UInt32 := do
  try
    LeanNative.Journey.main VouchJourneys.allJourneys args
      (wire := some (LeanNative.Journey.Wire.app VouchJourneys.taggedApp))
  finally
    VouchJourneys.cleanupCosigner
