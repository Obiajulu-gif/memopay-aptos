#[test_only]
module memopay::invoices_tests {
    use std::option;
    use std::signer;
    use std::string;
    use aptos_std::ed25519;
    use aptos_std::from_bcs;
    use aptos_framework::account;
    use aptos_framework::chain_id;
    use aptos_framework::fungible_asset::{Self, Metadata, MintRef};
    use aptos_framework::object::{Self, Object};
    use aptos_framework::primary_fungible_store;
    use aptos_framework::timestamp;
    use memopay::invoices;

    const ID: vector<u8> = x"1111111111111111111111111111111111111111111111111111111111111111";
    const CONTENT: vector<u8> = x"2222222222222222222222222222222222222222222222222222222222222222";
    const AMOUNT: u64 = 250_000; // 0.25 USDC
    const NOW: u64 = 1_000_000;
    const EXPIRES: u64 = 1_003_600;

    struct Setup has drop {
        asset: Object<Metadata>,
        other: Object<Metadata>,
        sk: ed25519::SecretKey,
        pk: vector<u8>,
        merchant: address,
    }

    fun make_asset(creator: &signer, seed: vector<u8>): (Object<Metadata>, MintRef) {
        let ctor = object::create_named_object(creator, seed);
        primary_fungible_store::create_primary_store_enabled_fungible_asset(
            &ctor, option::none(), string::utf8(seed), string::utf8(seed), 6,
            string::utf8(b""), string::utf8(b""),
        );
        (object::object_from_constructor_ref<Metadata>(&ctor), fungible_asset::generate_mint_ref(&ctor))
    }

    fun setup(framework: &signer, publisher: &signer, payer: &signer): Setup {
        timestamp::set_time_has_started_for_testing(framework);
        timestamp::update_global_time_for_test_secs(NOW);
        chain_id::initialize_for_test(framework, 2);
        account::create_account_for_test(signer::address_of(publisher));
        account::create_account_for_test(signer::address_of(payer));
        invoices::init_for_test(publisher);

        let (asset, mint) = make_asset(publisher, b"USDC");
        let (other, mint_other) = make_asset(publisher, b"FAKE");
        primary_fungible_store::mint(&mint, signer::address_of(payer), 1_000_000);
        primary_fungible_store::mint(&mint_other, signer::address_of(payer), 1_000_000);

        let (sk, vpk) = ed25519::generate_keys();
        let merchant = from_bcs::to_address(ed25519::validated_public_key_to_authentication_key(&vpk));
        account::create_account_for_test(merchant);
        Setup { asset, other, sk, pk: ed25519::validated_public_key_to_bytes(&vpk), merchant }
    }

    fun sign(s: &Setup, asset: Object<Metadata>, amount: u64, expires: u64): vector<u8> {
        let msg = invoices::signing_message(ID, s.merchant, object::object_address(&asset), amount, CONTENT, expires);
        ed25519::signature_to_bytes(&ed25519::sign_arbitrary_bytes(&s.sk, msg))
    }

    fun pay_with(payer: &signer, s: &Setup, asset: Object<Metadata>, amount: u64, sig: vector<u8>) {
        invoices::pay(payer, ID, s.merchant, asset, amount, CONTENT, EXPIRES, s.pk, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    fun pays_exact_amount_to_merchant(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        pay_with(payer, &s, s.asset, AMOUNT, sig);
        assert!(primary_fungible_store::balance(s.merchant, s.asset) == AMOUNT, 0);
        assert!(primary_fungible_store::balance(@0xB0B, s.asset) == 1_000_000 - AMOUNT, 1);
        assert!(invoices::status_of(s.merchant, ID) == 1, 2);
        assert!(primary_fungible_store::balance(@memopay, s.asset) == 0, 3); // never holds funds
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x30001, location = memopay::invoices)]
    fun cannot_pay_twice(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        pay_with(payer, &s, s.asset, AMOUNT, sig);
        pay_with(payer, &s, s.asset, AMOUNT, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x50003, location = memopay::invoices)]
    fun rejects_lower_amount_than_signed(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        pay_with(payer, &s, s.asset, AMOUNT - 1, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x50003, location = memopay::invoices)]
    fun rejects_other_asset_than_signed(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        pay_with(payer, &s, s.other, AMOUNT, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x30002, location = memopay::invoices)]
    fun rejects_expired_invoice(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        timestamp::update_global_time_for_test_secs(EXPIRES);
        pay_with(payer, &s, s.asset, AMOUNT, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x50004, location = memopay::invoices)]
    fun rejects_key_that_is_not_the_merchants(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let (sk2, vpk2) = ed25519::generate_keys();
        let msg = invoices::signing_message(ID, s.merchant, object::object_address(&s.asset), AMOUNT, CONTENT, EXPIRES);
        let sig = ed25519::signature_to_bytes(&ed25519::sign_arbitrary_bytes(&sk2, msg));
        invoices::pay(payer, ID, s.merchant, s.asset, AMOUNT, CONTENT, EXPIRES, ed25519::validated_public_key_to_bytes(&vpk2), sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x30001, location = memopay::invoices)]
    fun cancelled_invoice_cannot_be_paid(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        invoices::cancel(&account::create_signer_for_test(s.merchant), ID);
        assert!(invoices::status_of(s.merchant, ID) == 2, 0);
        pay_with(payer, &s, s.asset, AMOUNT, sig);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    fun cancel_only_touches_callers_invoices(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        invoices::cancel(payer, ID); // someone else cancels "their" invoice with the same id
        pay_with(payer, &s, s.asset, AMOUNT, sig); // merchant's invoice still pays
        assert!(invoices::status_of(s.merchant, ID) == 1, 0);
    }

    #[test(framework = @aptos_framework, publisher = @memopay, payer = @0xB0B)]
    #[expected_failure(abort_code = 0x10006, location = memopay::invoices)]
    fun merchant_cannot_pay_itself(framework: &signer, publisher: &signer, payer: &signer) {
        let s = setup(framework, publisher, payer);
        let sig = sign(&s, s.asset, AMOUNT, EXPIRES);
        pay_with(&account::create_signer_for_test(s.merchant), &s, s.asset, AMOUNT, sig);
    }
}
