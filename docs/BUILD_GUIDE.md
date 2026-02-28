# PayShield — Step-by-Step Build Guide

## How to Use This Guide

Each step below is one prompt. Copy the prompt into Claude (or your AI coding tool), let it build the feature, then **run the tests** listed in the "✅ Gate" section before moving to the next step. Never skip a gate — bugs compound.

The order is intentional: each step depends on the one before it.

**Estimated time:** 15-20 steps × 20-40 min each = 2-3 days of focused building.

---

## PHASE 1: SMART CONTRACTS (Steps 1-8)

---

### STEP 1 — Project Bootstrap & EscrowVault Foundation

**What:** Set up the Foundry project, install OpenZeppelin, and get the EscrowVault compiling and passing basic tests.

**Prompt:**
```
I'm building PayShield, a decentralized payroll escrow protocol on Arbitrum.

I have a Foundry project at contracts/solidity/ with:
- src/EscrowVault.sol (the core escrow contract — ATTACHED)
- src/MockUSDC.sol (mock ERC-20 with 6 decimals — ATTACHED)
- src/interfaces/IPayShield.sol (interfaces — ATTACHED)
- test/EscrowVault.t.sol (starter tests — ATTACHED)
- foundry.toml (config — ATTACHED)

Please:
1. Review EscrowVault.sol for any bugs or issues
2. Fix any compilation errors
3. Make sure all tests in EscrowVault.t.sol pass
4. Add these additional tests:
   - test_deposit_multipleEscrows: employer deposits 3 escrows for different workers
   - test_release_withInsurance: release with insurance opt-in, verify premium goes to insurancePool
   - test_workerEscrowIds: verify getWorkerEscrowIds returns correct IDs after multiple deposits
   - test_fuzz_deposit(uint256 amount): fuzz the deposit amount (bound between 1e6 and 1e12)
5. Run `forge test -vvv` and show me the output

Do NOT modify the core design (immutable, no admin keys).
```

**✅ Gate — all must pass before Step 2:**
```bash
cd contracts/solidity
forge install OpenZeppelin/openzeppelin-contracts
forge build    # zero errors
forge test     # all tests pass
```

---

### STEP 2 — EscrowVault: Batch Deposits & Edge Cases

**What:** Add the `batchDeposit` function for employer payroll + hardened edge case tests.

**Prompt:**
```
I have a working EscrowVault.sol (ATTACHED). Now add:

1. A `batchDeposit` function that lets employers deposit for multiple workers in one tx:
   - Takes arrays: workers[], amounts[], releaseTimes[], insuranceOptIns[], taskHashes[]
   - Single transferFrom for total amount (gas efficient)
   - Max 100 workers per batch
   - Emits individual WageDeposited events for each
   - Returns array of escrow IDs

2. Add comprehensive tests:
   - test_batchDeposit_basic: deposit for 5 workers, verify all escrows created
   - test_batchDeposit_revert_lengthMismatch: arrays of different lengths
   - test_batchDeposit_revert_tooLarge: 101 workers
   - test_batchDeposit_totalTransfer: verify only 1 transferFrom for total
   - test_release_doubleRelease_revert: try releasing same escrow twice
   - test_dispute_afterRelease_revert: dispute an already-released escrow
   - test_cancel_byNonEmployer_revert: worker tries to cancel
   - test_resolveDispute_fullToWorker: 100% to worker (workerShareBps = 10000)
   - test_resolveDispute_fullToEmployer: 0% to worker (workerShareBps = 0)

3. Run `forge test -vvv` and show output.
```

**✅ Gate:**
```bash
forge test -vvv     # all tests pass, including batch + edge cases
forge snapshot      # save gas snapshot for reference
```

---

### STEP 3 — RecoveryModule: Social Recovery for Lost Passkeys

**What:** Build the guardian-based recovery contract. This is critical for the target audience.

**Prompt:**
```
I'm building a social recovery module for PayShield smart accounts (ERC-4337 wallets with Passkey auth). When a worker loses their phone, guardians can collectively restore access.

Create contracts/solidity/src/RecoveryModule.sol:

Requirements:
- Worker designates 2-5 guardians during setup (configureGuardians)
- Configurable threshold (e.g., 2-of-3)
- Guardians call approveRecovery(account, newPublicKeyHash) to vote
- All guardians must agree on the same newPublicKeyHash
- After threshold met, a 48-hour timelock starts
- After timelock, anyone calls executeRecovery() to finalize
- Legitimate owner can cancelRecovery() during timelock to prevent theft
- Owner can updateGuardians() at any time
- View functions: getGuardians(), getRecoveryStatus(), isGuardian()
- Events for every state change

Also create test/RecoveryModule.t.sol with:
- test_configureGuardians: set up 3 guardians with threshold 2
- test_approveRecovery_fullFlow: 2 guardians approve → wait 48h → execute
- test_approveRecovery_revert_notGuardian: non-guardian tries to approve
- test_approveRecovery_revert_keyMismatch: guardians disagree on new key
- test_cancelRecovery: owner cancels during timelock
- test_executeRecovery_revert_timelockNotExpired: try executing too early
- test_executeRecovery_revert_thresholdNotMet: only 1 of 3 approved
- test_updateGuardians: owner changes guardian set

Run `forge test --match-contract RecoveryModule -vvv`.
```

**✅ Gate:**
```bash
forge test --match-contract RecoveryModule -vvv   # all pass
```

---

### STEP 4 — InsurancePool: Premiums + Claims + Parametric Triggers

**What:** Community micro-insurance with auto-approval for small claims and parametric triggers.

**Prompt:**
```
Create contracts/solidity/src/InsurancePool.sol for PayShield.

Requirements:
- Receives premiums from EscrowVault via creditPremium(worker, amount)
- Workers file claims with fileClaim(amount, reason)
- Claims under autoApproveThreshold ($500) auto-pay instantly
- Larger claims go to community voting: voteClaim(claimId, approve)
  - Resolve after 10 votes, majority wins
- Parametric claims: triggerParametricClaim() — auto-pay, no vote needed
  - Only callable by governance
- Safety features:
  - 30-day waiting period before new members can claim
  - Monthly payout cap: 50% of pool balance per month (auto-resets)
  - Max single claim: $5,000
- Use SafeERC20 for all token transfers
- Use ReentrancyGuard on payout functions

Create test/InsurancePool.t.sol with:
- test_creditPremium: verify premium tracking
- test_fileClaim_autoApprove: small claim auto-approved and paid
- test_fileClaim_requiresVote: large claim goes to pending
- test_voteClaim_approved: 6 yes vs 4 no → approved and paid
- test_voteClaim_rejected: 4 yes vs 6 no → rejected
- test_fileClaim_revert_waitingPeriod: new member claims too early
- test_fileClaim_revert_monthlyCapExceeded: cap prevents payout
- test_parametricClaim: governance triggers auto-payout
- test_parametricClaim_revert_notGovernance: non-governance tries

Run `forge test --match-contract InsurancePool -vvv`.
```

**✅ Gate:**
```bash
forge test --match-contract InsurancePool -vvv   # all pass
```

---

### STEP 5 — PaymasterGateway: Gasless UX with Abuse Prevention

**What:** ERC-4337 paymaster that sponsors gas for workers. Rate-limited.

**Prompt:**
```
Create contracts/solidity/src/PaymasterGateway.sol for PayShield.

This is a simplified ERC-4337 paymaster for the hackathon. Don't import the full ERC-4337 stack — create a standalone contract that demonstrates the logic:

Requirements:
- Allowlisted contracts: only sponsor calls to PayShield contracts
- Rate limit: max 10 sponsored txs per wallet per day (auto-reset)
- Global daily budget: configurable, auto-pauses if exceeded
- Governance-only functions: addAllowlisted(), setDailyBudget(), pause()
- View: getDailyUsage(wallet), isAllowlisted(contract), isPaused()
- Event: GasSponsored(address indexed wallet, address indexed target, uint256 cost)

For the hackathon demo, this contract holds ETH and the frontend calls it
to check eligibility before submitting UserOperations to a bundler.

Create test/PaymasterGateway.t.sol with:
- test_sponsorship_basic: wallet calls allowlisted contract, gas tracked
- test_sponsorship_revert_notAllowlisted: call to random contract denied
- test_sponsorship_revert_dailyLimit: 11th call in a day reverts
- test_sponsorship_dailyReset: new day resets counter
- test_sponsorship_revert_globalBudget: budget exceeded → paused
- test_governance_addAllowlisted: only governance can add contracts
- test_pause_unpause: governance pauses/unpauses

Run `forge test --match-contract PaymasterGateway -vvv`.
```

**✅ Gate:**
```bash
forge test --match-contract PaymasterGateway -vvv  # all pass
forge test                                          # ALL tests across ALL contracts pass
```

---

### STEP 6 — IncomeOracle: Stylus/Rust Scoring Engine

**What:** Build the income reputation scoring algorithm in Rust/Stylus.

**Prompt:**
```
I have a Stylus project at contracts/stylus/income-oracle/ with a stub lib.rs (ATTACHED) and Cargo.toml (ATTACHED).

Implement the full IncomeOracle with:

1. record_payment(worker, amount, employer):
   - Only callable by authorized reporters (EscrowVault contracts)
   - Updates: total_earned, total_payments, unique_employers, timestamps
   - Updates rolling_90d_earned with time-decay approximation
   - Recomputes reputation_score

2. compute_reputation_score — weighted composite:
   - 30% earnings (log scale, caps at $50K)
   - 25% payment frequency (payments per month)
   - 20% employer diversity (caps at 10 unique)
   - 15% consistency score
   - 10% account age (caps at 365 days)
   - Output: 0-10000 (basis points)

3. Helper functions:
   - log_score(value, max) — logarithmic scale using sqrt approximation
   - linear_score(value, max) — linear 0-10000
   - sqrt_approx(x) — Babylonian method
   - update_rolling_90d — decay-based rolling window

4. Admin: add_authorized_reporter(address) — only governance

5. Views: get_reputation, get_profile, get_rolling_90d

Write Rust unit tests (using stylus_sdk::testing::TestVM):
- test_record_single_payment: verify all fields update
- test_record_multiple_payments: 5 payments, verify score increases
- test_employer_diversity: same employer doesn't double count
- test_reputation_score_range: score is always 0-10000
- test_unauthorized_reporter: non-authorized caller reverts

Run `cargo test` and show output.
Note: use Stylus SDK v0.6.0 patterns. Use TestVM for mock environment.
```

**✅ Gate:**
```bash
cd contracts/stylus/income-oracle
cargo build          # compiles
cargo test           # all Rust tests pass
cargo stylus check   # valid WASM (if devnode running)
```

---

### STEP 7 — Deployment Script: Local + Testnet

**What:** Foundry deployment script that deploys all Solidity contracts in the right order.

**Prompt:**
```
Create contracts/solidity/script/Deploy.s.sol — a Foundry deployment script for PayShield.

Deployment order (dependencies matter):
1. Deploy MockUSDC (only on testnet/local, skip on mainnet)
2. Deploy IncomeOracle placeholder (address for Stylus oracle, or a mock for local)
3. Deploy InsurancePool
4. Deploy RecoveryModule
5. Deploy EscrowVault (pass incomeOracle, insurancePool, governance, treasury addresses)
6. Deploy PaymasterGateway
7. Configure: authorize EscrowVault as reporter on IncomeOracle
8. Configure: authorize EscrowVault as caller on InsurancePool
9. Configure: add EscrowVault + InsurancePool to Paymaster allowlist
10. Log all deployed addresses

Use forge-std Script base. Support both local (anvil) and Arbitrum Sepolia.

Also create script/DeployLocal.s.sol specifically for `anvil`:
- Deploy everything
- Mint 1M USDC to test accounts
- Create a sample escrow for demo purposes

Run: `forge script script/DeployLocal.s.sol --rpc-url http://localhost:8545 --broadcast`
```

**✅ Gate:**
```bash
# Terminal 1: start anvil
anvil --chain-id 31337

# Terminal 2: deploy
forge script script/DeployLocal.s.sol --rpc-url http://localhost:8545 --broadcast -vvv
# All contracts deploy, addresses logged, sample escrow created
```

---

### STEP 8 — Integration Tests: Full Flow End-to-End

**What:** Test the complete workflow across all contracts working together.

**Prompt:**
```
Create contracts/solidity/test/Integration.t.sol — end-to-end integration tests for PayShield.

Test the full user journey:

1. test_fullFlow_depositReleaseScore:
   - Deploy all contracts (EscrowVault, InsurancePool, MockIncomeOracle, Paymaster)
   - Employer deposits $1000 for worker (with insurance opt-in)
   - Employer confirms release
   - Verify: worker gets net payment, treasury gets fee, insurancePool gets premium
   - Verify: income oracle records the payment

2. test_fullFlow_disputeAndResolve:
   - Deposit → worker raises dispute → governance resolves 60/40
   - Verify: correct split between worker and employer

3. test_fullFlow_timelockAutoRelease:
   - Deposit with 7-day timelock → warp 7 days → anyone triggers release
   - Verify: worker receives funds

4. test_fullFlow_cancelWithinGrace:
   - Deposit → employer cancels within 1 hour → full refund

5. test_fullFlow_insuranceClaim:
   - Worker has premium history → files small claim → auto-approved → paid

6. test_fullFlow_recoveryJourney:
   - Worker sets up guardians → "loses phone" → 2 guardians approve → wait 48h → execute recovery

7. test_fullFlow_batchPayroll:
   - Employer batch-deposits for 10 workers → release all → verify each worker paid

Run `forge test --match-contract Integration -vvv`.
```

**✅ Gate:**
```bash
forge test --match-contract Integration -vvv   # all 7 flows pass
forge test                                      # ALL tests (unit + integration) pass
forge test | grep -c "PASS"                    # count total passing tests
```

---

## PHASE 2: FRONTEND (Steps 9-14)

---

### STEP 9 — Frontend: Project Setup + Wallet Connection

**What:** Next.js app with Wagmi/Viem, connecting to Arbitrum Sepolia.

**Prompt:**
```
Set up a Next.js 14 (App Router) frontend for PayShield at frontend/.

Requirements:
- TypeScript, Tailwind CSS
- Wagmi v2 + Viem for wallet connection
- Target chain: Arbitrum Sepolia (chainId 421614)
- Wallet options: injected (MetaMask) + WalletConnect
- Layout: dark navy background (#0a0e27), teal accents (#14b8a6), gold (#f59e0b)
- Pages: / (landing), /worker (dashboard), /employer (portal)
- Components: ConnectButton, Header, Layout

The landing page should show:
- PayShield logo/name
- "Secure Payroll for the World's Workers" tagline
- Connect Wallet button
- Brief feature cards (Escrow Protection, Income Identity, Micro-Insurance)

Make sure `npm run dev` starts without errors and the wallet connects.
DO NOT use any external UI libraries besides Tailwind. Keep it minimal.
```

**✅ Gate:**
```bash
cd frontend
npm install
npm run build     # builds without errors
npm run dev       # starts on localhost:3000
# Manual: open browser, verify landing page renders, wallet connects
```

---

### STEP 10 — Frontend: Employer Deposit Flow

**What:** Employer can deposit USDC into escrow for a worker.

**Prompt:**
```
Build the employer deposit flow at frontend/src/app/employer/page.tsx.

Requirements:
- Form: worker address, amount (USDC), release date, task description, insurance opt-in toggle
- On submit:
  1. Check USDC approval (approve if needed)
  2. Call EscrowVault.deposit()
  3. Show transaction status (pending → confirmed)
  4. Display escrow ID and summary on success
- Show employer's active escrows (from getEmployerEscrowIds)
- Each escrow shows: worker address, amount, release date, status, and a "Release Early" button
- Release Early button calls vault.release(escrowId)

Use the contract ABIs from the Foundry build output.
Create a hook: useEscrowVault() that wraps all contract interactions.
Create a component: EscrowCard that displays one escrow.

Test against local anvil with deployed contracts.
```

**✅ Gate:**
```bash
npm run build    # no errors
# Manual test:
# 1. Connect as employer
# 2. Deposit 100 USDC for a worker address
# 3. See escrow appear in "Active Escrows" list
# 4. Click "Release Early" → worker receives funds
```

---

### STEP 11 — Frontend: Worker Dashboard

**What:** Worker sees their escrows, claims wages, views income score.

**Prompt:**
```
Build the worker dashboard at frontend/src/app/worker/page.tsx.

Requirements:
- Show all worker's escrows (from getWorkerEscrowIds)
- Each escrow shows: employer, amount, release date, status
- Active escrows show countdown to auto-release
- "Claim" button appears when timelock expired → calls vault.release()
- "Dispute" button on active escrows → calls vault.raiseDispute()
- Income Score section:
  - Display reputation score (0-100, from IncomeOracle)
  - Show: total earned, payments received, unique employers
  - Progress bar visualization
- Insurance section:
  - Show premium balance
  - "File Claim" button → form with amount + reason
  - List of past claims with status

Create hooks: useWorkerDashboard(), useIncomeScore(), useInsurance()
Create components: EscrowList, ScoreCard, ClaimForm

Test against local anvil — deposit as employer, then switch to worker wallet and verify dashboard shows the escrow.
```

**✅ Gate:**
```bash
npm run build
# Manual test:
# 1. As employer: deposit 500 USDC for worker
# 2. Switch to worker wallet
# 3. See escrow in dashboard with correct amount/countdown
# 4. Warp time (or have employer release) → claim funds
# 5. Verify income score updates after claim
```

---

### STEP 12 — Frontend: Passkey Authentication (WebAuthn)

**What:** Replace MetaMask with Passkey-based biometric login.

**Prompt:**
```
Add Passkey (WebAuthn) authentication to PayShield frontend.

For the hackathon demo, implement a simplified Passkey flow:
1. "Sign Up" → triggers navigator.credentials.create() → registers a Passkey
2. "Sign In" → triggers navigator.credentials.get() → authenticates with biometric
3. On successful auth, derive a local signer key that signs ERC-4337 UserOperations
4. Show the user's smart account address (counterfactual, from the Passkey public key)

Components needed:
- PasskeyAuth: handles create/get WebAuthn credentials
- OnboardingFlow: 3-step wizard:
  Step 1: "Sign up with fingerprint" (create Passkey)
  Step 2: "Add a backup" (create second Passkey — simulated for demo)
  Step 3: "Choose recovery contacts" (enter 2-3 addresses for guardians)

For the hackathon, the Passkey → smart account link can be simulated
(actual ERC-4337 bundler integration comes in Step 14). The key is
demonstrating the UX flow — judges care that it FEELS like a normal app.

Use the Web Authentication API (navigator.credentials).
Display the Passkey credential ID and public key for debugging.
```

**✅ Gate:**
```bash
npm run build
# Manual test (must use HTTPS or localhost):
# 1. Click "Sign Up" → browser prompts for biometric → Passkey created
# 2. Click "Sign In" → biometric prompt → authenticated
# 3. Onboarding flow completes all 3 steps
# 4. Smart account address displayed
```

---

### STEP 13 — Frontend: Recovery Flow UI

**What:** UI for setting up guardians and executing recovery.

**Prompt:**
```
Add the recovery flow UI to the PayShield frontend.

Two views needed:

1. Guardian Setup (part of onboarding, Step 3):
   - Input 2-3 guardian wallet addresses
   - Select threshold (e.g., 2 of 3)
   - Call RecoveryModule.configureGuardians()
   - Show confirmation with guardian list

2. Recovery Page (/recover):
   - For guardians: "I'm helping someone recover"
     → Enter the account address to recover
     → Enter the new passkey public key hash
     → Call RecoveryModule.approveRecovery()
     → Show approval status (X of Y confirmed)
   - Status display:
     → How many guardians have approved
     → Timelock countdown (48 hours)
     → "Execute Recovery" button (active after timelock)
   - For account owner: "Cancel Recovery" button (if they regain access)

Create components: GuardianSetup, RecoveryStatus, GuardianApproval
Create hook: useRecovery()
```

**✅ Gate:**
```bash
npm run build
# Manual test:
# 1. Set up 3 guardians during onboarding
# 2. Open /recover as guardian 1 → approve recovery
# 3. Open as guardian 2 → approve → shows "2 of 3, timelock started"
# 4. Wait (or warp) → execute recovery
```

---

### STEP 14 — Backend: ERC-4337 Bundler Integration

**What:** Node.js backend that coordinates UserOperations with a bundler.

**Prompt:**
```
Set up the PayShield backend at backend/.

Requirements:
- Node.js + Express + TypeScript
- Endpoints:
  POST /api/userop/submit — accept a signed UserOperation, forward to bundler
  GET /api/escrows/:worker — return worker's escrows (from indexer/RPC)
  GET /api/score/:worker — return worker's income score
  GET /api/health — health check

- Bundler integration:
  Use Pimlico or Stackup bundler API
  Configure for Arbitrum Sepolia
  Submit UserOperations to the bundler's eth_sendUserOperation endpoint

- Paymaster coordination:
  Before submitting UserOp, check PaymasterGateway eligibility
  Attach paymaster data to the UserOp if eligible

- Error handling: return clear error messages for common failures

For the hackathon demo, a mock bundler mode is fine if API keys aren't available.
The key is showing the architecture works end-to-end.

Create package.json, tsconfig.json, src/index.ts, src/routes/, src/services/
```

**✅ Gate:**
```bash
cd backend
npm install
npm run dev         # starts on localhost:3001
curl localhost:3001/api/health   # returns { "status": "ok" }
```

---

## PHASE 3: POLISH & DEPLOY (Steps 15-17)

---

### STEP 15 — Deploy to Arbitrum Sepolia

**What:** Deploy all contracts to Arbitrum Sepolia testnet.

**Prompt:**
```
Deploy PayShield to Arbitrum Sepolia.

1. Update the Foundry deploy script for Arbitrum Sepolia:
   - Use real USDC on Sepolia (or deploy MockUSDC)
   - Set governance = deployer address (for hackathon)
   - Set treasury = deployer address (for hackathon)
   - Configure proper gas settings for Arbitrum

2. Deploy all contracts in order
3. Verify contracts on Arbiscan
4. Update frontend config with deployed addresses
5. Test the full flow on Sepolia:
   - Deposit as employer
   - Release as worker
   - Check income score
   - File insurance claim

Provide the deployment commands and the verified contract addresses.
```

**✅ Gate:**
```bash
# All contracts deployed and verified on Arbiscan
# Full flow works on Sepolia from the frontend
```

---

### STEP 16 — Stylus IncomeOracle: Deploy to Arbitrum Sepolia

**What:** Deploy the Rust/Stylus oracle to Arbitrum Sepolia alongside the Solidity contracts.

**Prompt:**
```
Deploy the Stylus IncomeOracle to Arbitrum Sepolia.

1. Build the WASM binary:
   cargo stylus check --endpoint https://sepolia-rollup.arbitrum.io/rpc

2. Deploy:
   cargo stylus deploy --endpoint https://sepolia-rollup.arbitrum.io/rpc --private-key $KEY

3. Activate the contract

4. Register with CacheManager for faster execution

5. Update EscrowVault's incomeOracle address (or deploy new EscrowVault pointing to it)

6. Authorize the EscrowVault as a reporter on the IncomeOracle

7. Test: deposit + release → verify income score updates

If Stylus deployment has issues on Sepolia, use a Solidity fallback implementation
of IncomeOracle (same interface, just in Solidity) and note in the readme that
production uses Stylus for gas savings.
```

**✅ Gate:**
```bash
cargo stylus check     # valid WASM
# IncomeOracle deployed and recording payments correctly
# OR: Solidity fallback deployed with note about Stylus roadmap
```

---

### STEP 17 — Demo Polish & Presentation

**What:** Final polish for the hackathon demo.

**Prompt:**
```
Polish the PayShield demo for the Arbitrum hackathon submission.

1. Landing page:
   - Add animation or visual showing the escrow flow
   - Statistics section: "X escrows created, $Y protected, Z workers served"
   - Call-to-action buttons for employer and worker flows

2. Demo script (create docs/DEMO_SCRIPT.md):
   - Step-by-step walkthrough for a 3-minute demo
   - Pre-loaded test data on Sepolia
   - Key talking points for judges at each step

3. Technical README update:
   - Architecture diagram (Mermaid or ASCII)
   - Contract addresses table
   - How to run locally
   - Security considerations
   - Arbitrum-specific features used (Stylus, Passkeys, AA, Orbit roadmap)

4. Code cleanup:
   - Remove console.logs and TODO comments
   - Add NatSpec comments to all public functions
   - Consistent formatting (forge fmt, prettier)

5. Create a short screencast-ready flow:
   Employer deposits → Worker sees escrow → Worker claims → Income score updates
```

**✅ Gate:**
```bash
# Full demo runs smoothly without errors
# README is complete and professional
# All code formatted and documented
```

---

## BONUS STEPS (if time permits)

---

### BONUS A — Zama FHE Proof of Concept

**Prompt:**
```
Create a proof-of-concept showing PayShield with Zama FHE encryption.

Using Zama's fhEVM Sepolia testnet coprocessor:
1. Create a simplified ConfidentialEscrow.sol that:
   - Imports fhevm/lib/TFHE.sol
   - Stores deposit amounts as euint64 (encrypted)
   - Deposits accept encrypted inputs (einput + proof)
   - Release decrypts and transfers
   - Only employer and worker can decrypt amounts (TFHE.allow)

2. Create a minimal frontend page (/demo/fhe):
   - Use fhevmjs SDK to encrypt deposit amount client-side
   - Submit encrypted deposit
   - Worker signs EIP-712 to decrypt their balance
   - Display: "Your balance: [decrypted amount]"

This doesn't need to be production-ready — just enough to show judges
that the privacy architecture works and is implementable.
```

---

### BONUS B — EAS Income Credentials

**Prompt:**
```
Integrate Ethereum Attestation Service (EAS) on Arbitrum to issue portable income credentials.

1. Register a PayShield schema on EAS (Arbitrum):
   Schema: "address worker, uint256 incomeScore, uint256 rolling90d, uint256 uniqueEmployers, uint256 timestamp, bool verified"

2. After each income score update, create an EAS attestation for the worker

3. Frontend: show "Your Verified Credentials" section with:
   - Link to EAS Scan showing the attestation
   - "Share with lender" button that copies the attestation UID
   - QR code for mobile sharing

Use the @ethereum-attestation-service/eas-sdk package.
EAS is already deployed on Arbitrum at 0xbD75f629A22Dc1ceD33dDA0b68c546A1c035c458.
```

---

### BONUS C — x402 Micropayment Integration

**Prompt:**
```
Add x402 protocol support for per-task micropayments.

Create a TaskPayment endpoint that:
1. Employer sets up an x402-compatible HTTP endpoint for a task
2. Worker completes the task and calls the endpoint
3. x402 auto-triggers an escrow deposit for the task payment
4. On task confirmation, escrow auto-releases

This demonstrates PayShield as infrastructure for the AI agent economy —
x402 is the hottest protocol in the Arbitrum ecosystem right now and
showing integration will significantly impress judges.

Create a simple demo: "AI Agent pays human worker for data labeling task"
```

---

## TESTING CHECKLIST (before submission)

```
□ forge test — ALL Solidity tests pass (unit + integration)
□ cargo test — ALL Rust tests pass
□ npm run build (frontend) — no errors
□ npm run build (backend) — no errors
□ Full flow on Arbitrum Sepolia: deposit → release → score update
□ Passkey auth works on mobile Chrome/Safari
□ Recovery flow: set guardians → approve → execute
□ Insurance: file claim → auto-approve small claim
□ No admin keys on EscrowVault (verify on Arbiscan)
□ README complete with architecture diagram + addresses
□ Demo runs in under 3 minutes without errors
```

---

## ARCHITECTURE REFERENCE

```
┌──────────────────────────────────────────────────────────────────┐
│                        FRONTEND (Next.js PWA)                    │
│  Passkey Auth → Worker Dashboard → Employer Portal → Recovery    │
└──────────────┬───────────────────────────────┬───────────────────┘
               │                               │
               ▼                               ▼
┌──────────────────────┐         ┌──────────────────────────┐
│  BACKEND (Node.js)   │         │  BUNDLER (Pimlico)       │
│  API + UserOp relay  │────────►│  ERC-4337 UserOperations │
└──────────────────────┘         └────────────┬─────────────┘
                                              │
               ┌──────────────────────────────┘
               ▼
┌──────────────────────────────────────────────────────────────────┐
│                     ARBITRUM ONE / SEPOLIA                        │
│                                                                   │
│  ┌─────────────┐  ┌──────────────┐  ┌─────────────────────────┐ │
│  │ EscrowVault │  │IncomeOracle  │  │  InsurancePool          │ │
│  │ (Solidity)  │─►│(Stylus/Rust) │  │  (Solidity + UUPS)     │ │
│  │ IMMUTABLE   │  │ Gas-efficient│  │  Parametric + Voted     │ │
│  └─────────────┘  └──────────────┘  └─────────────────────────┘ │
│                                                                   │
│  ┌─────────────┐  ┌──────────────┐  ┌─────────────────────────┐ │
│  │ Recovery    │  │ Paymaster    │  │  EAS (Attestations)     │ │
│  │ Module      │  │ Gateway      │  │  Income Credentials     │ │
│  │ Guardians   │  │ Gasless UX   │  │  Already on Arbitrum    │ │
│  └─────────────┘  └──────────────┘  └─────────────────────────┘ │
└──────────────────────────────────────────────────────────────────┘
```
