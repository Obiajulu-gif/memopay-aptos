# MemoPay on Aptos

Invoice links that settle and reconcile themselves on-chain, in Circle USDC on Aptos.

MemoPay started on Circle's Arc chain ([memopay](https://github.com/Obiajulu-gif/memopay)) and also runs on Arbitrum, Base and Celo ([memopay-evm](https://github.com/Obiajulu-gif/memopay-evm)). This repo is a Move rewrite for Aptos.

## How a payment works

1. **The merchant signs the invoice terms off-chain** with their account's Ed25519 key, so it costs no gas. The terms are invoice id, merchant, asset, exact amount, content hash and expiry. The signed message also includes the chain id and the module address, so a signature can't be replayed on another network or deployment.
2. **The payer sends one `pay` transaction** with the terms and the merchant's signature. The module then:
   - checks that the signing key is the merchant account's current authentication key;
   - checks the signature;
   - refuses paid, cancelled and expired invoices, zero amounts and self-payment;
   - moves exactly the signed amount of the signed asset from the payer to the merchant with `primary_fungible_store::transfer`;
   - emits `InvoicePaid`.
3. **Anyone can verify the payment** from the transaction's `InvoicePaid` event. `status_of(merchant, id)` returns 0 (open), 1 (paid) or 2 (cancelled).

The module has no admin, holds no funds and needs no token approvals. Clients never encode the signed bytes themselves: they call the `signing_message` view function, so the bytes signed off-chain always match what the module checks on-chain.

## Repo layout

```
move/sources/invoices.move        the memopay::invoices module
move/tests/invoices_tests.move    9 Move unit tests
scripts/demo.ts                   testnet demo with the Aptos TS SDK
GRANT.md                          draft Aptos Payments Grant application
```

## Run it

Install the [Aptos CLI](https://aptos.dev/build/cli), then run the unit tests:

```bash
cd move && aptos move test --dev
```

Testnet, using a throwaway key in the CLI profile `memopay-testnet`:

1. Fund the profile's address with testnet APT from the [Aptos faucet](https://aptos.dev/network/faucet).
2. Fund the same address with testnet USDC from the [Circle faucet](https://faucet.circle.com).
3. Publish the module, then run the demo:

```bash
cd move && aptos move publish --profile memopay-testnet --named-addresses memopay=memopay-testnet
cd .. && npm install && npx tsx scripts/demo.ts
```

## Tests

All 9 Move tests pass:

- happy path, including that the module never holds the payer's funds;
- paying the same invoice twice;
- paying less than the signed amount;
- paying in a different asset from the one signed;
- an expired invoice;
- a signing key that isn't the merchant's;
- a cancelled invoice;
- cancellation only affecting the caller's own invoices;
- a merchant trying to pay itself.

## Status (honest)

- The module and its tests are complete. The testnet deployment and demo payment will be recorded here once the testnet account is funded.
- Only single-key Ed25519 merchant accounts are supported. Multi-key and keyless accounts are on the roadmap.
- There are no users yet. The Arc mainnet original has one 0.05 USDC self-test payment.

## License

MIT
