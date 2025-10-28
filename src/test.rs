// ============================================================================
// TESTS
// ============================================================================

#[cfg(test)]
mod test;

#[cfg(test)]
mod tests {
    use super::*;
    use soroban_sdk::{Env, BytesN};

    #[test]
    fn it_works_add() {
        let env = Env::default();
        let result = TokenAlm::add(env, 2, 2);
        assert_eq!(result, 4);
    }

    #[test]
    fn initialize_rejects_empty_name() {
        let env = Env::default();
        let admin = Address::from_account_id(&env, BytesN::from_array(&env, &[0u8; 32]).into());
        let empty = String::from_str(&env, "");
        let s = String::from_str(&env, "TKN");

        let res = TokenAlm::initialize(env.clone(), admin, empty, s, 8);
        match res {
            Err(TokenError::InvalidMetadata) => {}
            _ => panic!("Expected InvalidMetadata error"),
        }
    }

    #[test]
    fn initialize_rejects_long_name() {
        let env = Env::default();
        let admin = Address::from_contract_id(&env, &BytesN::from_array(&env, &[1u8; 32]));
        // build a long name exceeding MAX_NAME_LENGTH using a Rust native String, then convert
        let long_native = "a".repeat(MAX_NAME_LENGTH + 1);
        let long = String::from_slice(&env, &long_native);
        let sym = String::from_slice(&env, "TKN");
        let res = TokenAlm::initialize(env.clone(), admin, long, sym, 8);
        match res {
            Err(TokenError::InvalidMetadata) => {}
            _ => panic!("Expected InvalidMetadata error for long name"),
        }
    }

    #[test]
    fn initialize_accepts_valid_metadata() {
        let env = Env::default();
        let admin = Address::from_contract_id(&env, &BytesN::from_array(&env, &[2u8; 32]));
        let name = String::from_slice(&env, "My Token");
        let sym = String::from_slice(&env, "MTK");
        let res = TokenAlm::initialize(env.clone(), admin.clone(), name.clone(), sym.clone(), 6);
        assert!(res.is_ok());
        assert_eq!(TokenAlm::name(env.clone()), name);
        assert_eq!(TokenAlm::symbol(env.clone()), sym);
        assert_eq!(TokenAlm::decimals(env.clone()), 6u32);
        assert_eq!(TokenAlm::total_supply(env.clone()), 0u128);
    }
}