# Living Specification

## 1. Walking skeleton: Alice creates a vault and co-signs her first spend

Alice configures a 2-of-2 vault with rolling-window and lifetime limits, authenticates with Face ID, and receives a MAC-tagged co-signature from the live co-signer.

### Steps

- ✓ Alice creates a vault with per-spend, rolling-window, and lifetime caps
- ✓ Alice approves 60 sats to bc1q-bob at block 100 behind Face ID

### Visual Checkpoints

- `01-vault-ready` — Alice Treasury shows Window spend 0 of 250, Lifetime spend 0 of 500, and Connected co-signer
- `02-first-spend-approved` — Alice Treasury shows Approved 60 sats to bc1q-bob with Window spend 60 of 250 and Lifetime spend 60 of 500

## 2. Rolling window blocks a burst, then frees budget as blocks advance while lifetime cap holds

Spends inside the 10-block window accumulate against the 250-sat window cap; advancing past 10 blocks expires old window spends without ever resetting the 350-sat lifetime ceiling.

### Steps

- ✓ Alice opens a vault with a 250-sat 10-block window and a 350-sat lifetime cap
- ✓ Two 100-sat spends at blocks 10 and 12 fill 200 of 250 in the rolling window
- ✓ A 60-sat spend at block 19 breaches the 250-sat window cap and is refused
- ✓ At block 20 the block-10 spend expires, freeing budget for a 90-sat spend
- ✓ Even after another window expires at block 40, a 70-sat spend is refused by the 350-sat lifetime cap

### Visual Checkpoints

- `03-window-burst-refused` — Rolling Vault shows Refused: exceeds rolling window cap with Window spend 200 of 250
- `04-window-rollover-approved` — Rolling Vault shows Approved 90 sats to bc1q-rollover with Window spend 190 of 250 and Lifetime spend 290 of 350
- `05-lifetime-cap-refused` — Rolling Vault shows Refused: exceeds lifetime vault cap with Lifetime spend 290 of 350

## 3. Policy bouncer refuses zero amounts, backward blocks, and per-spend breaches without moving the ledger

After one valid spend anchors the ledger at block 50, the co-signer rejects zero-value, non-monotone block, and over-limit single spends while keeping totals unchanged.

### Steps

- ✓ Alice creates a vault and records a 40-sat spend at block 50
- ✓ A zero-amount spend is refused without changing the ledger
- ✓ A spend claiming block 49 below last block 50 is refused
- ✓ A 101-sat spend above the 100-sat per-spend cap is refused

### Visual Checkpoints

- `06-policy-bouncer-refusals` — Bouncer Vault shows Refused: exceeds max per spend with Lifetime spend 40 of 500 and Approved spends 1

## 4. Faults fail closed: cancelled Face ID and an offline co-signer never approve a spend

Device authentication failure and co-signer loss both fail closed: neither fault advances the ledger or records an approval.

### Steps

- ✓ Alice creates a vault while the co-signer is online
- ✓ Cancelling Face ID blocks the spend locally before contacting the co-signer
- ✓ Stopping the co-signer process makes the next spend fail closed as unreachable

### Visual Checkpoints

- `07-offline-cosigner-fails-closed` — Fail-Closed Vault shows Co-signer unreachable and Unreachable with Window spend 0 of 250 and Approved spends 0
