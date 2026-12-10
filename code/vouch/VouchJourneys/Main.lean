import LeanNative.Journey
import LeanNative.Journey.Wire
import LeanNative.Journey.English
import LeanNative.TagDeriving
import VouchApp.App
import VouchJourneys.Harness

/-! # VouchJourneys: End-to-end English Journeys against a real `vouch-cosigner` TCP process

One source of truth generates four verification artifacts:
1. Fast headless `--wire` check + `coverage.json` across `Msg`, `Cmd`, and shell capabilities;
2. Living Markdown specification (`vouch-journeys --spec <dir> --spec-out SPEC.md`);
3. Real iOS Simulator glass execution (`framework/native/ci/ui-tests`);
4. Multimodal Journey QA audit (`framework/native/ci/journey-qa`). -/

deriving instance LeanNative.Tag for VouchApp.Host, VouchApp.Msg, VouchApp.Cmd

namespace VouchJourneys
open LeanNative LeanNative.Journey LeanNative.Journey.English

def taggedApp : Native.App VouchApp.Model VouchApp.Msg VouchApp.Cmd VouchApp.Host :=
  VouchApp.mkApp Native.Tagging.derived

-- #region walking_skeleton_journey
def walkingSkeleton : Journey :=
  journey "Walking skeleton: Alice creates a vault and co-signs her first spend"
    "Alice configures a 2-of-2 vault with rolling-window and lifetime limits, authenticates with Face ID, and receives a MAC-tagged co-signature from the live co-signer."
  where
    step "Alice creates a vault with per-spend, rolling-window, and lifetime caps" do
      launchWithFreshCosigner
      enter "Alice Treasury" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      see "Co-signer" is "Connected"
      see "Owner key" is "Stored in Keychain"
      see "Status" is "Vault Alice Treasury ready"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 500"
      checkpoint "01-vault-ready"
        "Alice Treasury shows Window spend 0 of 250, Lifetime spend 0 of 500, and Connected co-signer"

    step "Alice approves 60 sats to bc1q-bob at block 100 behind Face ID" do
      enter "bc1q-bob" into "Recipient"
      enter "60" into "Amount"
      enter "100" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Approved 60 sats to bc1q-bob"
      see "Window spend" is "60 of 250"
      see "Lifetime spend" is "60 of 500"
      see "Last block" is "100"
      see "Approved spends" is "1"
      seePrefix "Co-signer" "Co-signed (mac-"
      checkpoint "02-first-spend-approved"
        "Alice Treasury shows Approved 60 sats to bc1q-bob with Window spend 60 of 250 and Lifetime spend 60 of 500"
-- #endregion walking_skeleton_journey

-- #region rolling_window_journey
def rollingWindowAndLifetime : Journey :=
  journey "Rolling window blocks a burst, then frees budget as blocks advance while lifetime cap holds"
    "Spends inside the 10-block window accumulate against the 250-sat window cap; advancing past 10 blocks expires old window spends without ever resetting the 350-sat lifetime ceiling."
  where
    step "Alice opens a vault with a 250-sat 10-block window and a 350-sat lifetime cap" do
      launchWithFreshCosigner
      enter "Rolling Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "350" into "Lifetime cap"
      click "Create vault"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 350"

    step "Two 100-sat spends at blocks 10 and 12 fill 200 of 250 in the rolling window" do
      enter "bc1q-ops-1" into "Recipient"
      enter "100" into "Amount"
      enter "10" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "100 of 250"
      enter "bc1q-ops-2" into "Recipient"
      enter "100" into "Amount"
      enter "12" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "200 of 250"
      see "Lifetime spend" is "200 of 350"

    step "A 60-sat spend at block 19 breaches the 250-sat window cap and is refused" do
      enter "bc1q-burst" into "Recipient"
      enter "60" into "Amount"
      enter "19" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds rolling window cap"
      see "Window spend" is "200 of 250"
      see "Lifetime spend" is "200 of 350"
      see "Approved spends" is "2"
      checkpoint "03-window-burst-refused"
        "Rolling Vault shows Refused: exceeds rolling window cap with Window spend 200 of 250"

    step "At block 20 the block-10 spend expires, freeing budget for a 90-sat spend" do
      enter "bc1q-rollover" into "Recipient"
      enter "90" into "Amount"
      enter "20" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Approved 90 sats to bc1q-rollover"
      see "Window spend" is "190 of 250"
      see "Lifetime spend" is "290 of 350"
      see "Approved spends" is "3"
      checkpoint "04-window-rollover-approved"
        "Rolling Vault shows Approved 90 sats to bc1q-rollover with Window spend 190 of 250 and Lifetime spend 290 of 350"

    step "Even after another window expires at block 40, a 70-sat spend is refused by the 350-sat lifetime cap" do
      enter "bc1q-drain" into "Recipient"
      enter "70" into "Amount"
      enter "40" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds lifetime vault cap"
      see "Lifetime spend" is "290 of 350"
      see "Approved spends" is "3"
      checkpoint "05-lifetime-cap-refused"
        "Rolling Vault shows Refused: exceeds lifetime vault cap with Lifetime spend 290 of 350"
-- #endregion rolling_window_journey

-- #region policy_bouncer_journey
def policyBouncerRefusals : Journey :=
  journey "Policy bouncer refuses zero amounts, backward blocks, and per-spend breaches without moving the ledger"
    "After one valid spend anchors the ledger at block 50, the co-signer rejects zero-value, non-monotone block, and over-limit single spends while keeping totals unchanged."
  where
    step "Alice creates a vault and records a 40-sat spend at block 50" do
      launchWithFreshCosigner
      enter "Bouncer Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      enter "bc1q-seed" into "Recipient"
      enter "40" into "Amount"
      enter "50" into "Block height"
      click "Approve with Face ID"
      see "Window spend" is "40 of 250"
      see "Last block" is "50"
      see "Approved spends" is "1"

    step "A zero-amount spend is refused without changing the ledger" do
      enter "bc1q-zero" into "Recipient"
      enter "0" into "Amount"
      enter "50" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: spend amount must be greater than zero"
      see "Lifetime spend" is "40 of 500"
      see "Approved spends" is "1"

    step "A spend claiming block 49 below last block 50 is refused" do
      enter "bc1q-rewind" into "Recipient"
      enter "20" into "Amount"
      enter "49" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: block height moved backward"
      see "Last block" is "50"
      see "Lifetime spend" is "40 of 500"

    step "A 101-sat spend above the 100-sat per-spend cap is refused" do
      enter "bc1q-oversize" into "Recipient"
      enter "101" into "Amount"
      enter "51" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Refused: exceeds max per spend"
      see "Window spend" is "40 of 250"
      see "Lifetime spend" is "40 of 500"
      see "Approved spends" is "1"
      checkpoint "06-policy-bouncer-refusals"
        "Bouncer Vault shows Refused: exceeds max per spend with Lifetime spend 40 of 500 and Approved spends 1"
-- #endregion policy_bouncer_journey

-- #region fault_journey
def faultsFailClosed : Journey :=
  journey "Faults fail closed: cancelled Face ID and an offline co-signer never approve a spend"
    "Device authentication failure and co-signer loss both fail closed: neither fault advances the ledger or records an approval."
  where
    step "Alice creates a vault while the co-signer is online" do
      launchWithFreshCosigner
      enter "Fail-Closed Vault" into "Vault name"
      enter "100" into "Max per spend"
      enter "250" into "Window cap"
      enter "10" into "Window blocks"
      enter "500" into "Lifetime cap"
      click "Create vault"
      see "Co-signer" is "Connected"
      see "Approved spends" is "0"

    if ← headless then
      step "Cancelling Face ID blocks the spend locally before contacting the co-signer" do
        failNext "auth"
        enter "bc1q-unauthed" into "Recipient"
        enter "50" into "Amount"
        enter "10" into "Block height"
        click "Approve with Face ID"
        see "Status" is "Face ID cancelled"
        see "Co-signer" is "Connected"
        see "Window spend" is "0 of 250"
        see "Approved spends" is "0"

    step "Stopping the co-signer process makes the next spend fail closed as unreachable" do
      stopActiveCosigner
      enter "bc1q-offline" into "Recipient"
      enter "50" into "Amount"
      enter "10" into "Block height"
      click "Approve with Face ID"
      see "Status" is "Co-signer unreachable"
      see "Co-signer" is "Unreachable"
      see "Window spend" is "0 of 250"
      see "Lifetime spend" is "0 of 500"
      see "Approved spends" is "0"
      checkpoint "07-offline-cosigner-fails-closed"
        "Fail-Closed Vault shows Co-signer unreachable and Unreachable with Window spend 0 of 250 and Approved spends 0"
-- #endregion fault_journey

def allJourneys : List Journey :=
  [ walkingSkeleton
  , rollingWindowAndLifetime
  , policyBouncerRefusals
  , faultsFailClosed ].map withManagedCosigner

end VouchJourneys

def main (args : List String) : IO UInt32 := do
  try
    LeanNative.Journey.main VouchJourneys.allJourneys args
      (wire := some (LeanNative.Journey.Wire.app VouchJourneys.taggedApp))
  finally
    VouchJourneys.cleanupActiveCosigner
