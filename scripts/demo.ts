// Aptos testnet demo: merchant signs an invoice off-chain (no gas), the payer pays it in one transaction,
// and the InvoicePaid event is read back.
//   1. Fund the CLI profile `memopay-testnet` with testnet APT (aptos.dev faucet) and testnet USDC (faucet.circle.com).
//   2. cd move && aptos move publish --profile memopay-testnet --named-addresses memopay=memopay-testnet
//   3. npx tsx scripts/demo.ts
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createHash, randomUUID } from 'node:crypto';
import { Account, Aptos, AptosConfig, Ed25519PrivateKey, Network, Hex } from '@aptos-labs/ts-sdk';

// APTOS_NETWORK=devnet uses the devnet profile and the no-value test token (move-testusd), because
// Circle USDC is not issued on devnet. Testnet (default) uses Circle's native USDC.
const NET = process.env.APTOS_NETWORK === 'devnet' ? 'devnet' : 'testnet';
const AMOUNT = 100_000; // 0.10 of a 6-decimal stablecoin

const aptos = new Aptos(new AptosConfig({ network: NET === 'devnet' ? Network.DEVNET : Network.TESTNET }));
const cfg = readFileSync(new URL('../.aptos/config.yaml', import.meta.url), 'utf8');
const profile = cfg.split(`memopay-${NET}:`)[1];
const pk = /private_key: "?(?:ed25519-priv-)?(0x[0-9a-fA-F]{64})/.exec(profile)![1];
const payer = Account.fromPrivateKey({ privateKey: new Ed25519PrivateKey(pk) }); // also the module publisher
const MODULE = `${payer.accountAddress.toString()}::invoices` as `${string}::${string}`;
const [testUsd] = NET === 'devnet'
  ? await aptos.view<[{ inner: string }]>({ payload: { function: `${payer.accountAddress.toString()}::test_usd::metadata`, functionArguments: [] } })
  : [{ inner: '0x69091fbab5f7d635ee7ac5098cf0c1efbe31d68fec0f2cd565e8d168daf52832' }]; // Circle USDC, Aptos testnet
const USDC = process.env.ASSET ?? testUsd.inner;

// Merchant key: throwaway testnet key kept in gitignored .env.testnet.
const envFile = new URL(`../.env.${NET}`, import.meta.url);
if (!existsSync(envFile)) writeFileSync(envFile, `MERCHANT_KEY=${Ed25519PrivateKey.generate().toString()}\n`);
const mk = /MERCHANT_KEY=(\S+)/.exec(readFileSync(envFile, 'utf8'))![1];
const merchant = Account.fromPrivateKey({ privateKey: new Ed25519PrivateKey(mk) });

async function submit(signer: Account, fn: `${string}::${string}::${string}`, args: any[]) {
  const txn = await aptos.transaction.build.simple({ sender: signer.accountAddress, data: { function: fn, functionArguments: args }, options: { maxGasAmount: 20_000, gasUnitPrice: 100 } });
  const res = await aptos.signAndSubmitTransaction({ signer, transaction: txn });
  return aptos.waitForTransaction({ transactionHash: res.hash });
}

// The merchant account must exist on-chain so its auth key can be checked: create it with a tiny APT transfer.
try { await aptos.getAccountInfo({ accountAddress: merchant.accountAddress }); }
catch { await submit(payer, '0x1::aptos_account::transfer', [merchant.accountAddress, 1_000_000]); }

if (NET === 'devnet') await submit(payer, `${payer.accountAddress.toString()}::test_usd::mint`, [payer.accountAddress, 1_000_000]);

const sha3 = (s: string) => createHash('sha3-256').update(s).digest();
const id = sha3(`memopay:v1:${randomUUID()}`);
const contentHash = sha3(JSON.stringify({ item: 'MemoPay Aptos testnet demo', amount: AMOUNT }));
const expiresAt = Math.floor(Date.now() / 1000) + 3600;

// Ask the module for the exact bytes to sign, so off-chain and on-chain encodings can never drift.
const [msgHex] = await aptos.view<[string]>({ payload: {
  function: `${MODULE}::signing_message`,
  functionArguments: [id, merchant.accountAddress, USDC, AMOUNT, contentHash, expiresAt],
} });
const signature = merchant.sign(Hex.fromHexInput(msgHex).toUint8Array());

const tx = await submit(payer, `${MODULE}::pay`, [
  id, merchant.accountAddress, USDC, AMOUNT, contentHash, expiresAt,
  merchant.publicKey.toUint8Array(), signature.toUint8Array(),
]);
const paid = (tx as any).events?.find((e: any) => e.type.endsWith('::invoices::InvoicePaid'));
const [status] = await aptos.view<[number]>({ payload: { function: `${MODULE}::status_of`, functionArguments: [merchant.accountAddress, id] } });
console.log(JSON.stringify({
  module: MODULE, merchant: merchant.accountAddress.toString(), success: (tx as any).success, status,
  event: paid?.data, network: NET, asset: USDC, explorer: `https://explorer.aptoslabs.com/txn/${tx.hash}?network=${NET}`,
}, null, 2));
