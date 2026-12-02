/// DEVNET-ONLY test stablecoin for the MemoPay demo, because Circle USDC is not issued on Aptos devnet.
/// Anyone can mint it; it has no value. Testnet and mainnet use Circle's native USDC instead.
module test_usd::test_usd {
    use std::option;
    use std::string;
    use aptos_framework::fungible_asset::{Self, Metadata, MintRef};
    use aptos_framework::object::{Self, Object};
    use aptos_framework::primary_fungible_store;

    const SEED: vector<u8> = b"MEMOPAY_TEST_USD";

    struct Refs has key { mint: MintRef }

    fun init_module(publisher: &signer) {
        let ctor = object::create_named_object(publisher, SEED);
        primary_fungible_store::create_primary_store_enabled_fungible_asset(
            &ctor, option::none(), string::utf8(b"Test USD (no value)"), string::utf8(b"tUSD"), 6,
            string::utf8(b""), string::utf8(b"https://github.com/Obiajulu-gif/memopay-aptos"),
        );
        move_to(&object::generate_signer(&ctor), Refs { mint: fungible_asset::generate_mint_ref(&ctor) });
    }

    #[view]
    public fun metadata(): Object<Metadata> {
        object::address_to_object<Metadata>(object::create_object_address(&@test_usd, SEED))
    }

    /// Open faucet: mints up to 1,000 tUSD per call to `to`.
    public entry fun mint(to: address, amount: u64) acquires Refs {
        assert!(amount <= 1_000_000_000, 1);
        let refs = borrow_global<Refs>(object::object_address(&metadata()));
        primary_fungible_store::mint(&refs.mint, to, amount);
    }
}
