/// MemoPay on Aptos: invoice links that settle and reconcile themselves on-chain.
///
/// The merchant signs the invoice terms off-chain with their account's Ed25519 key (no gas).
/// The payer submits one `pay` transaction carrying the terms and that signature. The module checks
/// the signature belongs to the merchant's account, refuses paid, cancelled or expired invoices, moves
/// exactly the signed amount of the signed fungible asset (Circle USDC) from the payer straight to the
/// merchant, and emits `InvoicePaid`. It has no admin and never holds funds.
module memopay::invoices {
    use std::bcs;
    use std::error;
    use std::signer;
    use std::vector;
    use aptos_std::ed25519;
    use aptos_std::smart_table::{Self, SmartTable};
    use aptos_framework::account;
    use aptos_framework::chain_id;
    use aptos_framework::event;
    use aptos_framework::fungible_asset::Metadata;
    use aptos_framework::object::{Self, Object};
    use aptos_framework::primary_fungible_store;
    use aptos_framework::timestamp;

    /// Domain tag prepended to every signed message, so a MemoPay signature can't be reused elsewhere.
    const DOMAIN: vector<u8> = b"MEMOPAY_APTOS_INVOICE_V1";

    const STATUS_PAID: u8 = 1;
    const STATUS_CANCELLED: u8 = 2;

    const E_NOT_OPEN: u64 = 1;
    const E_EXPIRED: u64 = 2;
    const E_BAD_SIGNATURE: u64 = 3;
    const E_KEY_NOT_MERCHANTS: u64 = 4;
    const E_ZERO_AMOUNT: u64 = 5;
    const E_SELF_PAYMENT: u64 = 6;

    /// The exact bytes the merchant signs are DOMAIN ‖ BCS(InvoiceTerms).
    struct InvoiceTerms has copy, drop {
        id: vector<u8>,          // 32-byte MemoPay invoice id: sha3_256("memopay:v1:" + uuid)
        merchant: address,       // receives the funds; its auth key must match the signing key
        asset: address,          // fungible asset metadata address (Circle USDC)
        amount: u64,             // asset units (USDC has 6 decimals)
        content_hash: vector<u8>,// sha3_256 of the canonical invoice JSON
        expires_at: u64,         // unix seconds
        chain_id: u8,            // binds the signature to one network
        module_address: address, // binds the signature to this deployment
    }

    struct InvoiceKey has copy, drop, store { merchant: address, id: vector<u8> }

    /// Status per (merchant, id); absent means open.
    struct Book has key { status: SmartTable<InvoiceKey, u8> }

    #[event]
    struct InvoicePaid has drop, store {
        id: vector<u8>,
        merchant: address,
        payer: address,
        asset: address,
        amount: u64,
        content_hash: vector<u8>,
    }

    #[event]
    struct InvoiceCancelled has drop, store { id: vector<u8>, merchant: address }

    fun init_module(publisher: &signer) {
        move_to(publisher, Book { status: smart_table::new() });
    }

    #[view]
    /// Bytes the merchant must sign for these terms on this network and deployment.
    public fun signing_message(
        id: vector<u8>, merchant: address, asset: address, amount: u64, content_hash: vector<u8>, expires_at: u64,
    ): vector<u8> {
        let terms = InvoiceTerms {
            id, merchant, asset, amount, content_hash, expires_at,
            chain_id: chain_id::get(), module_address: @memopay,
        };
        let msg = DOMAIN;
        vector::append(&mut msg, bcs::to_bytes(&terms));
        msg
    }

    #[view]
    /// 0 = open, 1 = paid, 2 = cancelled.
    public fun status_of(merchant: address, id: vector<u8>): u8 acquires Book {
        let book = borrow_global<Book>(@memopay);
        *smart_table::borrow_with_default(&book.status, InvoiceKey { merchant, id }, &0)
    }

    /// Pays an invoice. Only the signer pays, so a copied call can't move anyone else's funds.
    public entry fun pay(
        payer: &signer,
        id: vector<u8>,
        merchant: address,
        asset: Object<Metadata>,
        amount: u64,
        content_hash: vector<u8>,
        expires_at: u64,
        merchant_public_key: vector<u8>,
        merchant_signature: vector<u8>,
    ) acquires Book {
        let payer_addr = signer::address_of(payer);
        assert!(amount > 0, error::invalid_argument(E_ZERO_AMOUNT));
        assert!(payer_addr != merchant, error::invalid_argument(E_SELF_PAYMENT));
        assert!(timestamp::now_seconds() < expires_at, error::invalid_state(E_EXPIRED));

        let key = InvoiceKey { merchant, id };
        let book = borrow_global_mut<Book>(@memopay);
        assert!(!smart_table::contains(&book.status, key), error::invalid_state(E_NOT_OPEN));

        // The signing key must be the merchant account's current single Ed25519 key.
        let pk = ed25519::new_unvalidated_public_key_from_bytes(merchant_public_key);
        assert!(
            ed25519::unvalidated_public_key_to_authentication_key(&pk) == account::get_authentication_key(merchant),
            error::permission_denied(E_KEY_NOT_MERCHANTS),
        );
        let asset_addr = object::object_address(&asset);
        let msg = signing_message(id, merchant, asset_addr, amount, content_hash, expires_at);
        let sig = ed25519::new_signature_from_bytes(merchant_signature);
        assert!(ed25519::signature_verify_strict(&sig, &pk, msg), error::permission_denied(E_BAD_SIGNATURE));

        smart_table::add(&mut book.status, key, STATUS_PAID); // effects before the transfer
        primary_fungible_store::transfer(payer, asset, merchant, amount);
        event::emit(InvoicePaid { id, merchant, payer: payer_addr, asset: asset_addr, amount, content_hash });
    }

    /// Cancels one of the caller's own open invoices.
    public entry fun cancel(merchant: &signer, id: vector<u8>) acquires Book {
        let merchant_addr = signer::address_of(merchant);
        let key = InvoiceKey { merchant: merchant_addr, id };
        let book = borrow_global_mut<Book>(@memopay);
        assert!(!smart_table::contains(&book.status, key), error::invalid_state(E_NOT_OPEN));
        smart_table::add(&mut book.status, key, STATUS_CANCELLED);
        event::emit(InvoiceCancelled { id, merchant: merchant_addr });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }
}
