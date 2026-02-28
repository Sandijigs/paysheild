# PayShield — Decentralized Payroll Escrow & Financial Identity Protocol

> Built on Arbitrum | Stylus + Solidity | Passkeys + Account Abstraction | Zama FHE Privacy

## Quick Start

```bash
# Solidity contracts
cd contracts/solidity && forge install && forge build && forge test

# Stylus contracts  
cd contracts/stylus/income-oracle && cargo build && cargo test

# Frontend
cd frontend && npm install && npm run dev

# Backend
cd backend && npm install && npm run dev
```

## Architecture

- `contracts/solidity/` — Foundry project: EscrowVault, InsurancePool, RecoveryModule, Paymaster
- `contracts/stylus/` — Rust/WASM: IncomeOracle (gas-efficient scoring)
- `frontend/` — Next.js PWA with Passkey auth + Wagmi/Viem
- `backend/` — Node.js API for bundler coordination + notifications
- `docs/` — Architecture docs, research, prompt guide

See `docs/BUILD_GUIDE.md` for the step-by-step development plan.
