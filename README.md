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

## Deployments

**Aptos devnet** (2 Dec 2026):
- `memopay::invoices` module: [`0x6c95…0ffb::invoices`](https://explorer.aptoslabs.com/account/0x6c959632898785137f66df097c84f7653d6ad5d98f361ef9a6e197a276080ffb/modules?network=devnet), published in [tx 0x1049…f42e](https://explorer.aptoslabs.com/txn/0x104911233a8d5475c1910e738a5a4c41e4e9701da0aed37ecaf13c746f0bf42e?network=devnet).
- First paid invoice: [tx 0x3893…1b81](https://explorer.aptoslabs.com/txn/0x3893fe43a3c9f2ceef7b5c433ad216649bc0f4559bfdebb93cae8c8a9b761b81?network=devnet). 0.10 tUSD went from payer `0x6c95…0ffb` to merchant `0x654c…af6d`, `InvoicePaid` was emitted, and `status_of` now returns 1.
- Circle doesn't issue USDC on Aptos devnet, so this demo uses **tUSD**: a no-value test token that anyone can mint, from `move-testusd/` (metadata `0xc5b3…b69a`). On testnet and mainnet the same module takes Circle's native USDC.

Run the devnet demo yourself: `APTOS_NETWORK=devnet npx tsx scripts/demo.ts`.

## Repo layout

```
move/sources/invoices.move        the memopay::invoices module
move/tests/invoices_tests.move    9 Move unit tests
move-testusd/                     devnet-only test stablecoin (no value)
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

- The module, its tests and a live devnet payment are done. A testnet deployment with Circle USDC is next.
- Only single-key Ed25519 merchant accounts are supported. Multi-key and keyless accounts are on the roadmap.
- There are no users yet. The Arc mainnet original has one 0.05 USDC self-test payment.

## License

MIT
