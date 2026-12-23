# Living Specification

## Alice runs a co-signed vault from her first spend to a lost co-signer

Alice creates a co-signed vault with per-spend, rolling-window and lifetime caps, approves spends behind Face ID with an HMAC-SHA256-tagged receipt verified against the live co-signer, meets each policy refusal, sees the rolling window free budget while the lifetime cap holds, and sees the app fail closed when the co-signer process dies.

### Steps

- ✓ Alice creates 'Alice Treasury' with caps '100', '250' per '10' blocks and '300'
- ✓ Face ID and the co-signer approve '60' to 'bc1q-bob' at block '100'
- ✓ '100' to 'bc1q-ops' at block '102' fills '160 of 250', and '100' more at block '109' is 'Refused: exceeds rolling window cap'
- ✓ Amount '0', block '101' after '102', and '101' over the per-spend cap are each turned away, and 'Approved spends' stays '2'
- ✓ At block '110' the first spend has left the window, so '90' to 'bc1q-rollover' makes '190 of 250'
- ✓ At block '130' the window is empty, yet '60' to 'bc1q-drain' is 'Refused: exceeds lifetime vault cap'
- ✓ With the co-signer process stopped, '50' at block '131' fails closed as 'Co-signer unreachable'

### Visual Checkpoints

- `01-vault-ready` — 'Alice Treasury' shows 'Window spend' '0 of 250' and a 'Lifetime spend' cap of '300'
- `02-first-spend-approved` — 'Last block' reads '100' and 'Status' reads 'Approved 60 sats to' 'bc1q-bob'
- `03-window-burst-refused` — 'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'rolling window cap'
- `04-policy-bouncer-refusals` — 'Last block' stays '102' and 'Status' reads 'Refused: exceeds' 'max per spend'
- `05-window-rollover-approved` — 'Window spend' reads '190 of 250', 'Lifetime spend' reads '250 of 300' and 'Last block' reads '110'
- `06-lifetime-cap-refused` — 'Last block' stays '110' and 'Status' reads 'Refused: exceeds' 'lifetime vault cap'
- `07-offline-cosigner-fails-closed` — 'Last block' stays '110', 'Co-signer' reads 'Unreachable' and 'Status' reads 'Co-signer' 'unreachable'
