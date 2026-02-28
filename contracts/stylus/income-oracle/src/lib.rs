#![cfg_attr(not(any(test, feature = "export-abi")), no_main)]
extern crate alloc;

use stylus_sdk::alloy_primitives::{Address, U256};
use stylus_sdk::prelude::*;
use stylus_sdk::block;
use alloy_sol_types::sol;

sol! {
    event ScoreUpdated(address indexed worker, uint256 timestamp);
    event PaymentRecorded(address indexed worker, address indexed employer, uint256 timestamp);
}

sol_storage! {
    #[entrypoint]
    pub struct IncomeOracle {
        mapping(address => WorkerProfile) profiles;
        mapping(address => bool) authorized_reporters;
        address governance;
    }

    pub struct WorkerProfile {
        uint256 total_earned;
        uint256 total_payments;
        uint256 unique_employers;
        uint256 first_payment_time;
        uint256 last_payment_time;
        uint256 rolling_90d_earned;
        uint256 consistency_score;
        uint256 reputation_score;
        mapping(address => bool) known_employers;
    }
}

#[public]
impl IncomeOracle {
    pub fn record_payment(
        &mut self,
        worker: Address,
        amount: U256,
        employer: Address,
    ) -> Result<(), Vec<u8>> {
        // TODO: Implement in Build Step 6
        Ok(())
    }

    pub fn get_reputation(&self, worker: Address) -> U256 {
        self.profiles.getter(worker).reputation_score.get()
    }

    pub fn get_profile(&self, worker: Address) -> (U256, U256, U256, U256, U256) {
        let p = self.profiles.getter(worker);
        (
            p.total_earned.get(),
            p.total_payments.get(),
            p.unique_employers.get(),
            p.consistency_score.get(),
            p.reputation_score.get(),
        )
    }
}
