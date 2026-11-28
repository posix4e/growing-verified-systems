# Vouch, as its tests say

Generated directly from `vouch-test --spec`. Every bullet is a checked rule against `Vouch.Policy`.

## Approvals and ledger updates

Requests within every bound advance the window and lifetime totals.

- ✓ approves a request within all bounds and records its spend
- ✓ accumulates multiple requests inside the same block window

## Policy refusals

Any violated rule refuses the request and leaves the ledger untouched.

- ✓ refuses a zero-amount request and leaves the ledger unchanged
- ✓ refuses a request exceeding the per-request cap
- ✓ refuses a request whose cumulative total exceeds the window cap
- ✓ refuses a request whose block height moves backward

## Window resets and lifetime cap

Elapsed block windows reset the rolling budget while preserving the lifetime ceiling.

- ✓ resets window spend once windowBlocks have elapsed
- ✓ still enforces the lifetime cap across multiple reset windows

