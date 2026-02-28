// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {IIncomeOracle, IInsurancePool} from "./interfaces/IPayShield.sol";

/// @title PayShield EscrowVault
/// @notice Holds employer deposits in escrow with time-locks. IMMUTABLE — no admin keys.
/// @dev Non-custodial: funds only flow employer → contract → worker. No owner, no pause, no drain.
contract EscrowVault is ReentrancyGuard {
    using SafeERC20 for IERC20;

    // ══════════════════════════════════════════════════════════════════
    // IMMUTABLE STATE — set once at deployment, never changeable
    // ══════════════════════════════════════════════════════════════════

    address public immutable incomeOracle;
    address public immutable insurancePool;
    address public immutable governance;
    address public immutable treasury;
    uint256 public immutable protocolFeeBps;      // e.g., 30 = 0.3%
    uint256 public immutable insurancePremiumBps;  // e.g., 200 = 2%

    // ══════════════════════════════════════════════════════════════════
    // STORAGE
    // ══════════════════════════════════════════════════════════════════

    enum Status { Active, Released, Disputed, Resolved, Cancelled }

    struct Escrow {
        address employer;
        address worker;
        address token;
        uint256 amount;
        uint256 protocolFee;
        uint256 insurancePremium;
        uint256 depositTime;
        uint256 releaseTime;
        Status status;
        bytes32 taskHash;
    }

    uint256 public nextEscrowId;
    mapping(uint256 => Escrow) public escrows;
    mapping(address => uint256[]) public workerEscrows;
    mapping(address => uint256[]) public employerEscrows;
    mapping(address => bool) public approvedTokens;

    uint256 public constant CANCEL_GRACE_PERIOD = 1 hours;

    // ══════════════════════════════════════════════════════════════════
    // EVENTS
    // ══════════════════════════════════════════════════════════════════

    event WageDeposited(uint256 indexed escrowId, address indexed employer, address indexed worker, uint256 releaseTime, bytes32 taskHash);
    event WageReleased(uint256 indexed escrowId, address indexed worker, uint256 netAmount);
    event WageDisputed(uint256 indexed escrowId, address indexed disputedBy);
    event DisputeResolved(uint256 indexed escrowId, uint256 workerShareBps);
    event EscrowCancelled(uint256 indexed escrowId, address indexed employer);

    // ══════════════════════════════════════════════════════════════════
    // ERRORS
    // ══════════════════════════════════════════════════════════════════

    error ZeroAmount();
    error InvalidWorker();
    error ReleaseMustBeFuture();
    error TokenNotApproved();
    error NotActive();
    error TimelockNotExpired();
    error NotAuthorized();
    error GracePeriodExpired();
    error OnlyGovernance();
    error InvalidShare();
    error SelfEscrow();
    error BatchTooLarge();
    error LengthMismatch();

    // ══════════════════════════════════════════════════════════════════
    // CONSTRUCTOR — runs once, sets all immutables
    // ══════════════════════════════════════════════════════════════════

    constructor(
        address _incomeOracle,
        address _insurancePool,
        address _governance,
        address _treasury,
        uint256 _protocolFeeBps,
        uint256 _insurancePremiumBps,
        address[] memory _approvedTokens
    ) {
        require(_protocolFeeBps <= 100, "Fee too high");
        require(_insurancePremiumBps <= 500, "Premium too high");

        incomeOracle = _incomeOracle;
        insurancePool = _insurancePool;
        governance = _governance;
        treasury = _treasury;
        protocolFeeBps = _protocolFeeBps;
        insurancePremiumBps = _insurancePremiumBps;

        for (uint256 i = 0; i < _approvedTokens.length; i++) {
            approvedTokens[_approvedTokens[i]] = true;
        }
    }

    // ══════════════════════════════════════════════════════════════════
    // DEPOSIT
    // ══════════════════════════════════════════════════════════════════

    function deposit(
        address worker,
        address token,
        uint256 amount,
        uint256 releaseTime,
        bool insuranceOptIn,
        bytes32 taskHash
    ) external returns (uint256 escrowId) {
        if (amount == 0) revert ZeroAmount();
        if (worker == address(0)) revert InvalidWorker();
        if (worker == msg.sender) revert SelfEscrow();
        if (releaseTime <= block.timestamp) revert ReleaseMustBeFuture();
        if (!approvedTokens[token]) revert TokenNotApproved();

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        uint256 fee = (amount * protocolFeeBps) / 10_000;
        uint256 premium = insuranceOptIn ? (amount * insurancePremiumBps) / 10_000 : 0;

        escrowId = nextEscrowId++;
        escrows[escrowId] = Escrow({
            employer: msg.sender,
            worker: worker,
            token: token,
            amount: amount,
            protocolFee: fee,
            insurancePremium: premium,
            depositTime: block.timestamp,
            releaseTime: releaseTime,
            status: Status.Active,
            taskHash: taskHash
        });

        workerEscrows[worker].push(escrowId);
        employerEscrows[msg.sender].push(escrowId);

        emit WageDeposited(escrowId, msg.sender, worker, releaseTime, taskHash);
    }

    // ══════════════════════════════════════════════════════════════════
    // RELEASE
    // ══════════════════════════════════════════════════════════════════

    function release(uint256 escrowId) external nonReentrant {
        Escrow storage e = escrows[escrowId];
        if (e.status != Status.Active) revert NotActive();

        if (msg.sender != e.employer) {
            if (block.timestamp < e.releaseTime) revert TimelockNotExpired();
        }

        e.status = Status.Released;

        uint256 netPayment = e.amount - e.protocolFee - e.insurancePremium;

        IERC20(e.token).safeTransfer(e.worker, netPayment);

        if (e.protocolFee > 0) {
            IERC20(e.token).safeTransfer(treasury, e.protocolFee);
        }

        if (e.insurancePremium > 0) {
            IERC20(e.token).safeTransfer(insurancePool, e.insurancePremium);
        }

        // Notify income oracle (will revert silently if oracle is down)
        try IIncomeOracle(incomeOracle).recordPayment(e.worker, netPayment, e.employer) {} catch {}

        emit WageReleased(escrowId, e.worker, netPayment);
    }

    // ══════════════════════════════════════════════════════════════════
    // CANCEL (employer only, within grace period)
    // ══════════════════════════════════════════════════════════════════

    function cancel(uint256 escrowId) external nonReentrant {
        Escrow storage e = escrows[escrowId];
        if (e.status != Status.Active) revert NotActive();
        if (msg.sender != e.employer) revert NotAuthorized();
        if (block.timestamp > e.depositTime + CANCEL_GRACE_PERIOD) revert GracePeriodExpired();

        e.status = Status.Cancelled;
        IERC20(e.token).safeTransfer(e.employer, e.amount);

        emit EscrowCancelled(escrowId, e.employer);
    }

    // ══════════════════════════════════════════════════════════════════
    // DISPUTE
    // ══════════════════════════════════════════════════════════════════

    function raiseDispute(uint256 escrowId) external {
        Escrow storage e = escrows[escrowId];
        if (e.status != Status.Active) revert NotActive();
        if (msg.sender != e.worker && msg.sender != e.employer) revert NotAuthorized();

        e.status = Status.Disputed;
        emit WageDisputed(escrowId, msg.sender);
    }

    // ══════════════════════════════════════════════════════════════════
    // RESOLVE DISPUTE (governance only)
    // Funds ONLY go to worker and/or employer — never to a third party
    // ══════════════════════════════════════════════════════════════════

    function resolveDispute(uint256 escrowId, uint256 workerShareBps) external nonReentrant {
        if (msg.sender != governance) revert OnlyGovernance();
        if (workerShareBps > 10_000) revert InvalidShare();

        Escrow storage e = escrows[escrowId];
        if (e.status != Status.Disputed) revert NotActive();

        e.status = Status.Resolved;

        uint256 netAmount = e.amount - e.protocolFee;
        uint256 workerAmount = (netAmount * workerShareBps) / 10_000;
        uint256 employerRefund = netAmount - workerAmount;

        if (workerAmount > 0) {
            IERC20(e.token).safeTransfer(e.worker, workerAmount);
            try IIncomeOracle(incomeOracle).recordPayment(e.worker, workerAmount, e.employer) {} catch {}
        }
        if (employerRefund > 0) {
            IERC20(e.token).safeTransfer(e.employer, employerRefund);
        }
        if (e.protocolFee > 0) {
            IERC20(e.token).safeTransfer(treasury, e.protocolFee);
        }

        emit DisputeResolved(escrowId, workerShareBps);
    }

    // ══════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ══════════════════════════════════════════════════════════════════

    function getEscrow(uint256 escrowId) external view returns (Escrow memory) {
        return escrows[escrowId];
    }

    function getWorkerEscrowIds(address worker) external view returns (uint256[] memory) {
        return workerEscrows[worker];
    }

    function getEmployerEscrowIds(address employer) external view returns (uint256[] memory) {
        return employerEscrows[employer];
    }
}
