# VibeIndex

A synthetic asset protocol on the Stacks blockchain that issues VIBE tokens pegged to an aggregated social sentiment index. Users lock STX as collateral to mint synthetic VIBE tokens, and the token price is updated by authorized oracles submitting sentiment scores.

---

## Features

- **Collateralized minting**: Lock STX at a minimum 150% collateral ratio to mint VIBE tokens.
- **Proportional burning**: Burn VIBE tokens to reclaim a proportional share of locked collateral.
- **Oracle price feed**: Authorized oracles submit sentiment scores (0–100) and index prices; the contract uses the latest submission to price VIBE.
- **Liquidation engine**: Any user can liquidate an undercollateralized position (below 120% ratio) by providing the full minted VIBE amount and receiving the seized collateral plus a 10% bonus.
- **Collateral management**: Position holders can top up or withdraw excess collateral at any time, subject to the minimum collateral ratio.
- **SIP-010-inspired token transfers**: Direct transfers, approvals, and delegated `transfer-from` are supported.
- **Protocol fees**: A 0.3% fee is charged on collateral at mint and burn time and accumulates for the contract owner to withdraw.
- **Emergency controls**: The contract owner can pause all minting/burning and override the index price in circuit-breaker scenarios.

---

## Contract Functions

### Read-Only

| Function | Parameters | Description |
|---|---|---|
| `get-total-supply` | — | Returns total VIBE tokens in circulation. |
| `get-index-price` | — | Returns the current index price in microstx per VIBE. |
| `get-sentiment-score` | — | Returns the current aggregate sentiment score (0–100000000). |
| `get-last-price-update` | — | Returns the block height of the most recent price update. |
| `is-price-fresh` | — | Returns `true` if the price was updated within the last 144 blocks (~1 hour). |
| `get-token-balance` | `who: principal` | Returns the VIBE token balance of an address. |
| `get-position` | `who: principal` | Returns the raw collateral position record for an address, or `none`. |
| `get-position-health` | `who: principal` | Returns collateral ratio, health flag, and liquidatability flag for a position. |
| `get-allowance` | `owner: principal`, `spender: principal` | Returns the approved transfer allowance. |
| `get-protocol-fees` | — | Returns accumulated protocol fees in microstx. |
| `get-total-collateral` | — | Returns total STX locked across all positions. |
| `get-paused` | — | Returns `true` if minting and burning are paused. |
| `get-oracle-feed` | `oracle: principal` | Returns the most recent feed submission from a specific oracle. |
| `is-authorized-oracle` | `who: principal` | Returns `true` if the address is an active oracle. |
| `max-mintable` | `collateral-amount: uint` | Returns the maximum VIBE tokens mintable for a given collateral amount after fees. |

### Oracle Management

| Function | Parameters | Description |
|---|---|---|
| `add-oracle` | `oracle: principal` | Authorizes a new oracle address. Owner only. |
| `remove-oracle` | `oracle: principal` | Deactivates an existing oracle address. Owner only. |

### Price and Sentiment Feed

| Function | Parameters | Description |
|---|---|---|
| `submit-feed` | `score: uint`, `price: uint` | Submits a sentiment score (0–100000000) and index price (microstx per VIBE). Updates the global index price and sentiment score. Authorized oracles only. |

### Minting

| Function | Parameters | Description |
|---|---|---|
| `mint` | `collateral-ustx: uint`, `vibe-amount: uint` | Locks `collateral-ustx` microstx and mints `vibe-amount` VIBE tokens. Requires net collateral to meet the 150% minimum ratio. A 0.3% fee is deducted from the collateral before locking. If a position already exists, it is increased. |

### Burning

| Function | Parameters | Description |
|---|---|---|
| `burn` | `vibe-amount: uint` | Burns `vibe-amount` VIBE tokens and releases a proportional share of the locked collateral minus a 0.3% fee. Partial burns must leave the remaining position above the 150% minimum ratio. |

### Collateral Management

| Function | Parameters | Description |
|---|---|---|
| `add-collateral` | `extra-ustx: uint` | Deposits additional STX into an existing position to raise the collateral ratio. |
| `withdraw-collateral` | `amount-ustx: uint` | Withdraws excess STX from a position, provided the remaining collateral ratio stays at or above 150%. |

### Liquidation

| Function | Parameters | Description |
|---|---|---|
| `liquidate` | `target: principal` | Liquidates a position whose collateral ratio has fallen below 120%. The caller burns the full minted VIBE amount of the target and receives the target's collateral plus a 10% bonus, capped to the available collateral. Caller cannot liquidate their own position. |

### Token Transfers

| Function | Parameters | Description |
|---|---|---|
| `transfer` | `amount: uint`, `sender: principal`, `recipient: principal` | Transfers VIBE tokens directly. `tx-sender` must equal `sender`. |
| `approve` | `spender: principal`, `amount: uint` | Approves a spender to transfer up to `amount` VIBE tokens on the caller's behalf. |
| `transfer-from` | `amount: uint`, `owner: principal`, `recipient: principal` | Transfers VIBE tokens from `owner` to `recipient` using a previously approved allowance. |

### Admin

| Function | Parameters | Description |
|---|---|---|
| `set-paused` | `paused: bool` | Pauses or unpauses minting and burning. Owner only. |
| `withdraw-fees` | — | Transfers all accumulated protocol fees to the contract owner. Owner only. |
| `emergency-set-price` | `price: uint` | Overrides the index price directly and resets the price freshness timer. Owner only. For circuit-breaker use. |

---

## Error Codes

| Code | Constant | Meaning |
|---|---|---|
| u100 | `ERR-NOT-AUTHORIZED` | Caller is not permitted to call this function. |
| u101 | `ERR-INVALID-AMOUNT` | Amount is zero, negative, or otherwise invalid. |
| u102 | `ERR-INSUFFICIENT-BALANCE` | Caller does not have enough VIBE tokens. |
| u103 | `ERR-INSUFFICIENT-COLLATERAL` | Position does not hold enough collateral. |
| u104 | `ERR-INVALID-PRICE` | Sentiment score is out of the valid range. |
| u105 | `ERR-PRICE-STALE` | Last price update is older than 144 blocks. |
| u106 | `ERR-POSITION-NOT-FOUND` | No open position found for the given address. |
| u107 | `ERR-BELOW-MIN-COLLATERAL` | Operation would drop collateral ratio below 150%. |
| u108 | `ERR-ORACLE-NOT-AUTHORIZED` | Caller is not a registered oracle. |
| u109 | `ERR-ALREADY-ORACLE` | Address is already a registered oracle. |
| u110 | `ERR-NOT-ORACLE` | Address is not a registered oracle. |
| u111 | `ERR-INDEX-PAUSED` | Contract is paused; minting and burning are disabled. |
| u112 | `ERR-LIQUIDATION-NOT-VALID` | Position is not eligible for liquidation. |
| u113 | `ERR-ZERO-PRICE` | Price must be greater than zero. |
| u114 | `ERR-OVERFLOW` | Arithmetic overflow detected. |

---

## Key Parameters

| Parameter | Value | Description |
|---|---|---|
| `MIN-COLLATERAL-RATIO` | 150% | Minimum collateral ratio to open or maintain a position. |
| `LIQUIDATION-RATIO` | 120% | Collateral ratio below which a position can be liquidated. |
| `LIQUIDATION-BONUS` | 10% | Bonus paid to the liquidator out of seized collateral. |
| `PRICE-PRECISION` | 1,000,000 | Fixed-point denominator for prices (6 decimal places). |
| `MAX-PRICE-AGE` | 144 blocks | Maximum blocks before a price is considered stale (~1 hour). |
| `FEE-NUMERATOR / FEE-DENOMINATOR` | 3 / 1000 | Protocol fee of 0.3% applied to collateral on mint and burn. |
| `MAX-SENTIMENT-SCORE` | 100,000,000 | Represents a sentiment score of 100.00 (6 decimal precision). |

---

## Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for test scripts)
- [Stacks CLI](https://github.com/hirosystems/stacks.js) (for mainnet/testnet deployment)

---

## Installation

**1. Install Clarinet**

```bash
brew install clarinet
```

Or via the installer script:

```bash
curl -s https://platform.hiro.so/clarinet/install.sh | sh
```

**2. Clone the repository**

```bash
git clone https://github.com/your-org/vibe-index.git
cd vibe-index
```

**3. Initialize or verify the Clarinet project**

```bash
clarinet check
```

This validates the Clarity syntax and project configuration.

---

## Project Structure

```
vibe-index/
├── Clarinet.toml
├── contracts/
│   └── vibe-index.clar
├── tests/
│   └── vibe-index_test.ts
└── settings/
    ├── Devnet.toml
    ├── Testnet.toml
    └── Mainnet.toml
```

---

## Running Tests

```bash
clarinet test
```

To run a specific test file:

```bash
clarinet test tests/vibe-index_test.ts
```

---

## Local Development

Start an interactive Clarinet console with a simulated chain:

```bash
clarinet console
```

From the console, deploy and call functions directly:

```clarinet
;; Check initial price
(contract-call? .vibe-index get-index-price)

;; Submit a feed as the deployer (registered as the initial oracle)
(contract-call? .vibe-index submit-feed u60000000 u1500000)

;; Mint 1 VIBE with 2.5 STX collateral (2500000 microstx)
(contract-call? .vibe-index mint u2500000 u1000000)
```

---

## Deployment

### Testnet

**1.** Configure your deployer account in `settings/Testnet.toml` with a funded Stacks testnet address.

**2.** Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

**3.** After deployment, register your oracle address (or use the deployer, which is registered automatically at initialization):

```bash
stx call add-oracle '(principal "ST...ORACLE_ADDRESS")' \
  --contract-address ST...DEPLOYER.vibe-index \
  --testnet
```

### Mainnet

**1.** Configure `settings/Mainnet.toml` with your mainnet deployer address and private key.

**2.** Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

**3.** Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

**4.** Verify the contract on the [Stacks Explorer](https://explorer.stacks.co).

---

## Usage Walkthrough

### Minting VIBE Tokens

To mint VIBE tokens you must provide STX collateral at a minimum 150% ratio relative to the current index price.

```
required-collateral = (vibe-amount * index-price * 150) / (1000000 * 100)
```

Example: if `index-price` is `1000000` (1 STX per VIBE) and you want to mint `1000000` micro-VIBE (1 VIBE), the minimum net collateral is `1500000` microstx (1.5 STX). Add the 0.3% fee on top when specifying `collateral-ustx`.

### Monitoring Position Health

Call `get-position-health` with your address to retrieve your collateral ratio and whether your position is at risk of liquidation.

### Liquidating a Position

If a position's collateral ratio drops below 120%, any address holding sufficient VIBE tokens can call `liquidate` with the target's principal. The liquidator must hold at least as many VIBE tokens as the target has minted. Those tokens are burned, and the liquidator receives the target's full collateral plus a 10% bonus.

---

## License

MIT