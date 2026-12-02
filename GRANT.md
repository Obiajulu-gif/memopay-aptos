# Aptos Payments Grant: draft application (MemoPay)

Apply at https://aptosnetwork.com/grants/payments. This is a draft: check every figure before you submit.

## Project

**MemoPay**: invoice links that settle and reconcile themselves on-chain, in Circle USDC on Aptos.

**One-liner:** A merchant shares an invoice link, and the client pays the exact amount in USDC in one Aptos transaction. The invoice id, terms and payer are recorded in an on-chain event, so nobody matches transfers to invoices by hand.

## Problem

Freelancers and small businesses that bill in stablecoins still reconcile by hand. A plain token transfer carries no invoice reference. Someone has to match amounts and dates to invoices, chase underpayments and guess which client paid. Existing crypto checkouts either rely on off-chain references that get lost, or ask the payer to grant open-ended token approvals.

## Solution: what is built

`memopay::invoices` is a Move module with these properties:

- **Merchant signs off-chain.** The merchant signs the invoice terms with their account's Ed25519 key, so it costs them no gas. The signature is bound to the chain id and the module address.
- **Payer pays in one transaction.** The payer sends one `pay` transaction. The module checks that the signing key is the merchant account's current authentication key, then checks the signature.
- **Bad invoices are refused.** The module refuses paid, cancelled and expired invoices.
- **Exact amount, straight to the merchant.** It moves exactly the signed amount of the signed asset (Circle USDC) from the payer to the merchant using `primary_fungible_store::transfer`, then emits `InvoicePaid`.
- **No admin and no custody.** The module has no admin and never holds funds.
- **Signing can't drift.** Clients get the exact bytes to sign from the `signing_message` view function, so off-chain signing always matches what the module checks.

**Tests and repos:**
- 9 Move unit tests cover: payment, double payment, wrong amount, wrong asset, expiry, a non-merchant key, cancellation, cancel scope and self-payment.
- Code: https://github.com/Obiajulu-gif/memopay-aptos
- The same product already runs on Arc mainnet: https://github.com/Obiajulu-gif/memopay, live at https://memopay.vercel.app.
- EVM version for Arbitrum, Base and Celo: https://github.com/Obiajulu-gif/memopay-evm

## Traction (honest)

- **Built:** the Aptos module is built and tested. It is live on Aptos devnet, where a paid invoice settled on-chain: https://explorer.aptoslabs.com/txn/0x3893fe43a3c9f2ceef7b5c433ad216649bc0f4559bfdebb93cae8c8a9b761b81?network=devnet. The devnet demo uses a no-value test token, because Circle USDC isn't on devnet.
- **Users and revenue:** none yet. The Arc mainnet original has processed one 0.05 USDC self-test payment.
- **Distribution:** the founder co-founded ChainMove, a vehicle-financing startup in Nigeria with paying fleet users. That is where his experience of selling to small businesses comes from.

## Milestones (proposed)

| # | Milestone | Deliverable you can verify | Amount |
|---|---|---|---|
| 1 | Aptos mainnet launch with web app | Module published on mainnet. Invoice links and a pay page with Petra/Aptos Connect wallets. 20 merchants and 100 paid USDC invoices, visible as `InvoicePaid` events. | $8,000 |
| 2 | Gasless payments | Payers need no APT: Aptos Gas Station sponsors gas for invoice payments. 50 sponsored paid invoices. | $5,000 |
| 3 | Agent pay-per-call on Aptos | HTTP 402 paywall SDK, ported from memopay-evm, where an AI agent pays one invoice per API call. Published as an npm package with docs and 3 integrations. | $6,000 |
| 4 | Independent security review | Third-party review of `memopay::invoices`, public report, and fixes deployed. | $6,000 |

**Total ask: $25,000**, paid by milestone.

## Team

**Emmanuel Okoye**, founder and developer, Lagos, Nigeria.
- Full-stack and smart-contract developer: Move, Solidity, TypeScript.
- Built MemoPay on Arc, EVM and Aptos.
- Co-founded ChainMove.
- GitHub: https://github.com/Obiajulu-gif
