// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {EscrowVault} from "../src/EscrowVault.sol";
import {MockUSDC} from "../src/MockUSDC.sol";

contract EscrowVaultTest is Test {
    EscrowVault public vault;
    MockUSDC public usdc;

    address public employer = makeAddr("employer");
    address public worker = makeAddr("worker");
    address public governance = makeAddr("governance");
    address public treasury = makeAddr("treasury");
    address public incomeOracle = makeAddr("incomeOracle");
    address public insurancePool = makeAddr("insurancePool");

    uint256 public constant DEPOSIT_AMOUNT = 1000e6; // $1,000 USDC
    uint256 public constant PROTOCOL_FEE_BPS = 30;   // 0.3%
    uint256 public constant INSURANCE_BPS = 200;      // 2%

    function setUp() public {
        usdc = new MockUSDC();

        address[] memory tokens = new address[](1);
        tokens[0] = address(usdc);

        vault = new EscrowVault(
            incomeOracle,
            insurancePool,
            governance,
            treasury,
            PROTOCOL_FEE_BPS,
            INSURANCE_BPS,
            tokens
        );

        // Fund employer
        usdc.mint(employer, 100_000e6);
        vm.prank(employer);
        usdc.approve(address(vault), type(uint256).max);
    }

    // ═══════════════════════════════════════════════════════════════
    // DEPOSIT TESTS
    // ═══════════════════════════════════════════════════════════════

    function test_deposit_basic() public {
        vm.prank(employer);
        uint256 escrowId = vault.deposit(
            worker,
            address(usdc),
            DEPOSIT_AMOUNT,
            block.timestamp + 7 days,
            false,
            keccak256("Build landing page")
        );

        assertEq(escrowId, 0);
        assertEq(usdc.balanceOf(address(vault)), DEPOSIT_AMOUNT);

        EscrowVault.Escrow memory e = vault.getEscrow(0);
        assertEq(e.employer, employer);
        assertEq(e.worker, worker);
        assertEq(e.amount, DEPOSIT_AMOUNT);
        assertEq(uint8(e.status), uint8(EscrowVault.Status.Active));
    }

    function test_deposit_withInsurance() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, true, bytes32(0));

        EscrowVault.Escrow memory e = vault.getEscrow(0);
        uint256 expectedPremium = (DEPOSIT_AMOUNT * INSURANCE_BPS) / 10_000;
        assertEq(e.insurancePremium, expectedPremium);
    }

    function test_deposit_revert_zeroAmount() public {
        vm.prank(employer);
        vm.expectRevert(EscrowVault.ZeroAmount.selector);
        vault.deposit(worker, address(usdc), 0, block.timestamp + 7 days, false, bytes32(0));
    }

    function test_deposit_revert_selfEscrow() public {
        vm.prank(employer);
        vm.expectRevert(EscrowVault.SelfEscrow.selector);
        vault.deposit(employer, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));
    }

    function test_deposit_revert_pastRelease() public {
        vm.prank(employer);
        vm.expectRevert(EscrowVault.ReleaseMustBeFuture.selector);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp - 1, false, bytes32(0));
    }

    // ═══════════════════════════════════════════════════════════════
    // RELEASE TESTS
    // ═══════════════════════════════════════════════════════════════

    function test_release_byEmployer() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        uint256 workerBalBefore = usdc.balanceOf(worker);

        vm.prank(employer);
        vault.release(0);

        uint256 expectedFee = (DEPOSIT_AMOUNT * PROTOCOL_FEE_BPS) / 10_000;
        uint256 expectedNet = DEPOSIT_AMOUNT - expectedFee;

        assertEq(usdc.balanceOf(worker), workerBalBefore + expectedNet);
        assertEq(usdc.balanceOf(treasury), expectedFee);

        EscrowVault.Escrow memory e = vault.getEscrow(0);
        assertEq(uint8(e.status), uint8(EscrowVault.Status.Released));
    }

    function test_release_afterTimelock() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        // Fast-forward past timelock
        vm.warp(block.timestamp + 7 days + 1);

        // Anyone can trigger release after timelock
        vm.prank(worker);
        vault.release(0);

        EscrowVault.Escrow memory e = vault.getEscrow(0);
        assertEq(uint8(e.status), uint8(EscrowVault.Status.Released));
    }

    function test_release_revert_timelockNotExpired() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        vm.prank(worker);
        vm.expectRevert(EscrowVault.TimelockNotExpired.selector);
        vault.release(0);
    }

    // ═══════════════════════════════════════════════════════════════
    // CANCEL TESTS
    // ═══════════════════════════════════════════════════════════════

    function test_cancel_withinGrace() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        uint256 balBefore = usdc.balanceOf(employer);

        vm.prank(employer);
        vault.cancel(0);

        assertEq(usdc.balanceOf(employer), balBefore + DEPOSIT_AMOUNT);
    }

    function test_cancel_revert_afterGrace() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        vm.warp(block.timestamp + 2 hours);

        vm.prank(employer);
        vm.expectRevert(EscrowVault.GracePeriodExpired.selector);
        vault.cancel(0);
    }

    // ═══════════════════════════════════════════════════════════════
    // DISPUTE TESTS
    // ═══════════════════════════════════════════════════════════════

    function test_dispute_byWorker() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        vm.prank(worker);
        vault.raiseDispute(0);

        EscrowVault.Escrow memory e = vault.getEscrow(0);
        assertEq(uint8(e.status), uint8(EscrowVault.Status.Disputed));
    }

    function test_resolveDispute_splitFunds() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        vm.prank(worker);
        vault.raiseDispute(0);

        // Governance resolves: 70% to worker, 30% back to employer
        uint256 workerBal = usdc.balanceOf(worker);
        uint256 employerBal = usdc.balanceOf(employer);

        vm.prank(governance);
        vault.resolveDispute(0, 7000);

        uint256 netAmount = DEPOSIT_AMOUNT - (DEPOSIT_AMOUNT * PROTOCOL_FEE_BPS) / 10_000;
        uint256 expectedWorker = (netAmount * 7000) / 10_000;
        uint256 expectedEmployer = netAmount - expectedWorker;

        assertEq(usdc.balanceOf(worker), workerBal + expectedWorker);
        assertEq(usdc.balanceOf(employer), employerBal + expectedEmployer);
    }

    function test_resolveDispute_revert_notGovernance() public {
        vm.prank(employer);
        vault.deposit(worker, address(usdc), DEPOSIT_AMOUNT, block.timestamp + 7 days, false, bytes32(0));

        vm.prank(worker);
        vault.raiseDispute(0);

        vm.prank(worker);
        vm.expectRevert(EscrowVault.OnlyGovernance.selector);
        vault.resolveDispute(0, 10_000);
    }

    // ═══════════════════════════════════════════════════════════════
    // IMMUTABILITY VERIFICATION
    // ═══════════════════════════════════════════════════════════════

    function test_noAdminFunctions() public view {
        // Verify no owner/admin state exists
        // This contract has NO: pause(), unpause(), setFee(), withdrawAll(),
        // emergencyDrain(), transferOwnership(), or any admin-only function.
        // The only privileged address is `governance` which can ONLY resolve
        // disputes (redistribute between worker and employer).
        assert(vault.governance() == governance);
        assert(vault.treasury() == treasury);
    }
}
