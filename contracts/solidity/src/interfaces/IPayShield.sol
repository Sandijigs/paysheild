// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IIncomeOracle {
    function recordPayment(address worker, uint256 amount, address employer) external;
    function getReputation(address worker) external view returns (uint256);
}

interface IInsurancePool {
    function creditPremium(address worker, uint256 amount) external;
}

interface IRecoveryModule {
    function isRecoveryConfigured(address account) external view returns (bool);
}
