# QuadVote

Stake-based voting with vote escrow mechanics and quadratic voting for decentralized consensus on the Stacks blockchain.

## Overview

QuadVote is a governance smart contract written in Clarity that implements a decentralized voting system combining two well-established mechanisms: vote escrow (veToken) and quadratic voting. Participants lock STX tokens into an escrow for a chosen duration to receive vote-escrowed tokens (veQV), which represent their voting power. When casting votes on proposals, the quadratic cost model ensures that the power required to cast `n` votes is `n^2`, preventing any single large stakeholder from overwhelming the governance process through raw token weight alone.

The combination of time-weighted staking and quadratic cost distribution encourages long-term commitment to the protocol while maintaining proportional fairness in governance outcomes.

---

## Features

- **Vote Escrow (veQV):** Lock STX tokens to receive veQV tokens whose quantity scales with both the staked amount and chosen lock duration (1x to 4x multiplier).
- **Quadratic Voting:** Casting `n` votes on a proposal costs `n^2` veQV units, discouraging vote concentration and incentivizing broad participation.
- **Time-Weighted Voting Power:** Longer lock commitments (up to approximately 4 years) yield proportionally higher voting power, rewarding protocol alignment.
- **Lock Extension:** Existing escrow positions can be extended without withdrawing, with additional veQV minted to reflect the increased commitment.
- **Proposal Lifecycle Management:** Any veQV holder can submit proposals; proposals have a fixed voting window and require a quorum of accumulated quadratic votes before finalization.
- **Permissionless Finalization:** Once the voting window closes and quorum is met, any party can call `finalize-proposal` to record the outcome on-chain.
- **Non-Custodial:** Staked STX is held by the contract and returned in full when the lock expires.
- **Fungible veQV Token:** veQV is a standard Clarity fungible token (SIP-010 compatible structure) that is minted on stake and burned on vote or unstake.

---

## Technical Specifications

| Parameter | Value |
|---|---|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Token | veQV (fungible token, minted/burned by contract) |
| Minimum stake amount | 1,000,000 micro-STX (1 STX) |
| Minimum lock duration | 1,008 blocks (approximately 1 week at 10 min/block) |
| Maximum lock duration | 210,240 blocks (approximately 4 years) |
| Voting power multiplier range | 1x (minimum lock) to 4x (maximum lock) |
| Voting window | 1,008 blocks (approximately 1 week) |
| Quorum threshold | 100 total quadratic voting-power units |
| Voting options | 0 = Against, 1 = For, 2 = Abstain |
| Clarity version | 3 |
| Epoch | Latest |

### Voting Power Calculation

Voting power is calculated using a linear multiplier that scales with the chosen lock duration:

```
multiplier_100 = 100 + ((MAX_MULTIPLIER - 1) * 100 * offset) / range
voting_power   = (amount * multiplier_100) / 100
```

Where:
- `offset` is the lock duration minus the minimum lock duration
- `range` is the maximum lock duration minus the minimum lock duration
- `multiplier_100` is an integer in `[100, 400]` representing the multiplier with two decimal places of precision

### Quadratic Vote Cost

```
cost = num_votes ^ 2   (in veQV units)
```

A voter spending `cost` veQV units casts `sqrt(cost)` votes. The maximum votes available from a given balance is computed via an integer Newton-Raphson square root (20 iterations, floor result).

---

## Project Structure

```
QuadVote/
├── README.md
├── QuadVote_contract/
│   ├── Clarinet.toml               # Clarinet project configuration
│   ├── package.json                # Node.js dependencies for tests
│   ├── tsconfig.json               # TypeScript configuration
│   ├── vitest.config.js            # Vitest test runner configuration
│   ├── contracts/
│   │   └── QuadVote.clar           # Main contract source
│   ├── tests/
│   │   └── QuadVote.test.ts        # Test suite (Clarinet JS SDK)
│   └── settings/
│       ├── Devnet.toml             # Local development network configuration
│       ├── Testnet.toml            # Stacks testnet configuration
│       └── Mainnet.toml            # Stacks mainnet configuration
```

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later
- [npm](https://www.npmjs.com/) or [yarn](https://yarnpkg.com/)

### Setup

1. Clone the repository:

```bash
git clone <repository-url>
cd QuadVote
```

2. Install JavaScript dependencies for the test suite:

```bash
cd QuadVote_contract
npm install
```

3. Verify the Clarity contract compiles without errors:

```bash
clarinet check
```

---

## Usage Examples

All interactions with the contract occur through Clarity public functions. The examples below use the Clarinet console (`clarinet console`) or can be adapted to a Stacks.js application.

### Staking Tokens

Lock 10 STX for approximately 26 weeks (26,208 blocks) to receive vote-escrowed tokens:

```clarity
(contract-call? .QuadVote stake-tokens u10000000 u26208)
```

Returns `(ok <voting-power>)` where `voting-power` is the number of veQV minted.

### Checking Voting Power

```clarity
(contract-call? .QuadVote get-voting-power tx-sender)
```

### Checking Lock Information

```clarity
(contract-call? .QuadVote get-lock-info tx-sender)
```

Returns an optional tuple with `amount`, `lock-until`, `voting-power`, and `blocks-remaining`.

### Extending a Lock

Add 10,080 blocks (approximately 10 weeks) to an existing escrow position:

```clarity
(contract-call? .QuadVote extend-lock u10080)
```

Returns `(ok <new-voting-power>)`.

### Creating a Proposal

Any address holding veQV can create a proposal:

```clarity
(contract-call? .QuadVote create-proposal
  "Increase quorum threshold"
  "Proposal to raise the minimum quorum from 100 to 500 quadratic vote units.")
```

Returns `(ok <proposal-id>)`.

### Casting a Vote

Vote `for` (option `u1`) on proposal `u1` with 3 votes (costing 9 veQV):

```clarity
(contract-call? .QuadVote cast-vote u1 u3 u1)
```

Returns `(ok <cost>)` where `cost` is the number of veQV burned.

Vote options:
- `u0` - Against
- `u1` - For
- `u2` - Abstain

### Querying Maximum Votes Available

Determine how many votes can be cast from a given veQV balance of 81:

```clarity
(contract-call? .QuadVote max-votes-for-power u81)
;; Returns u9
```

### Finalizing a Proposal

Once the voting window closes and quorum is met, finalize proposal `u1`:

```clarity
(contract-call? .QuadVote finalize-proposal u1)
```

Returns `(ok true)` if the proposal passed (votes-for > votes-against), or `(ok false)` if it failed.

### Unstaking Tokens

After the lock period expires, withdraw staked STX:

```clarity
(contract-call? .QuadVote unstake-tokens)
```

Returns `(ok <amount>)` where `amount` is the STX returned to the caller.

---

## Contract Functions Documentation

### Public Functions

#### `stake-tokens (amount uint) (lock-duration uint)`

Locks `amount` micro-STX into escrow for `lock-duration` blocks. Mints veQV tokens to the caller proportional to the stake amount and time multiplier. A principal may only have one active escrow position at a time.

- `amount`: Must be at least `1,000,000` (1 STX in micro-units)
- `lock-duration`: Must be between `1,008` and `210,240` blocks (inclusive)
- Returns: `(ok voting-power)` on success

Error conditions:
- `ERR-INVALID-AMOUNT (u108)`: Amount below minimum
- `ERR-INVALID-DURATION (u109)`: Duration out of bounds
- `ERR-ALREADY-STAKED (u101)`: Caller already has an active escrow

---

#### `unstake-tokens`

Withdraws staked STX after the lock period expires. Burns all remaining veQV held by the caller and deletes the escrow record.

- Returns: `(ok amount)` — the number of micro-STX returned to the caller

Error conditions:
- `ERR-NO-STAKE (u102)`: Caller has no escrow position
- `ERR-LOCK-NOT-EXPIRED (u103)`: Current block height is before `lock-until`

---

#### `extend-lock (additional-blocks uint)`

Extends the expiry of an existing escrow position by `additional-blocks`. Recalculates voting power based on the remaining duration from the new unlock height, and mints any additional veQV earned by the extension.

- `additional-blocks`: Must be greater than `0`; new total duration must not exceed `MAX-LOCK-DURATION`
- Returns: `(ok new-voting-power)`

Error conditions:
- `ERR-NO-STAKE (u102)`: Caller has no escrow position
- `ERR-INVALID-DURATION (u109)`: Extension would exceed maximum lock duration or is zero

---

#### `create-proposal (title string-ascii 80) (description string-ascii 256)`

Creates a new governance proposal. The caller must hold a positive veQV balance. The proposal voting window opens immediately at the current block height and closes after `VOTING-WINDOW` (1,008) blocks.

- `title`: Up to 80 ASCII characters
- `description`: Up to 256 ASCII characters
- Returns: `(ok proposal-id)`

Error conditions:
- `ERR-NOT-AUTHORIZED (u100)`: Caller holds no veQV

---

#### `cast-vote (proposal-id uint) (num-votes uint) (option uint)`

Casts `num-votes` quadratic votes on an active proposal. Burns `num-votes^2` veQV from the caller. Each principal may vote at most once per proposal.

- `proposal-id`: ID of an existing proposal
- `num-votes`: Number of votes to cast (must be greater than 0)
- `option`: `u0` (Against), `u1` (For), or `u2` (Abstain)
- Returns: `(ok cost)` where `cost = num-votes^2`

Error conditions:
- `ERR-PROPOSAL-NOT-FOUND (u104)`: Proposal does not exist
- `ERR-PROPOSAL-NOT-ACTIVE (u105)`: Proposal voting window is not open or proposal is already executed
- `ERR-ALREADY-VOTED (u106)`: Caller has already voted on this proposal
- `ERR-INVALID-OPTION (u111)`: Option is not 0, 1, or 2
- `ERR-INVALID-AMOUNT (u108)`: num-votes is 0
- `ERR-INSUFFICIENT-POWER (u107)`: Caller's veQV balance is less than the quadratic cost

---

#### `finalize-proposal (proposal-id uint)`

Marks a proposal as executed after its voting window has closed and quorum is satisfied. Can be called by any account. Returns the outcome of the vote.

- `proposal-id`: ID of the proposal to finalize
- Returns: `(ok true)` if votes-for > votes-against; `(ok false)` otherwise

Error conditions:
- `ERR-PROPOSAL-NOT-FOUND (u104)`: Proposal does not exist
- `ERR-PROPOSAL-STILL-ACTIVE (u110)`: Voting window has not yet closed
- `ERR-PROPOSAL-NOT-ACTIVE (u105)`: Proposal is already finalized
- `ERR-QUORUM-NOT-MET (u112)`: Total quadratic power spent is below `QUORUM-THRESHOLD` (100)

---

### Read-Only Functions

#### `get-escrow (staker principal)`

Returns the escrow record for `staker`, or `none` if no position exists.

```clarity
{
  amount:       uint,   ;; raw STX locked
  lock-until:   uint,   ;; block height at which tokens unlock
  voting-power: uint    ;; veQV minted at stake time
}
```

---

#### `get-voting-power (user principal)`

Returns the current veQV balance of `user`. This is the available voting power, which decreases as votes are cast (veQV is burned with each vote).

---

#### `get-proposal (proposal-id uint)`

Returns the full proposal record, or `none` if not found.

```clarity
{
  proposer:      principal,
  title:         string-ascii,
  description:   string-ascii,
  start-block:   uint,
  end-block:     uint,
  executed:      bool,
  votes-for:     uint,
  votes-against: uint,
  votes-abstain: uint,
  total-power:   uint   ;; total quadratic cost spent across all votes
}
```

---

#### `get-voter-receipt (proposal-id uint) (voter principal)`

Returns the vote receipt for a given `(proposal, voter)` pair, or `none` if the voter has not voted.

```clarity
{
  votes-cast: uint,   ;; number of votes cast (n)
  option:     uint    ;; 0 = against, 1 = for, 2 = abstain
}
```

---

#### `get-proposal-count`

Returns the total number of proposals ever created as a `uint`.

---

#### `get-lock-info (staker principal)`

Returns a convenience tuple for a staker's lock position, including computed `blocks-remaining`, or `none` if no position exists.

```clarity
{
  amount:           uint,
  lock-until:       uint,
  voting-power:     uint,
  blocks-remaining: uint
}
```

---

#### `max-votes-for-power (power uint)`

Returns the maximum number of quadratic votes that can be cast from a veQV balance of `power`. Computed as `floor(sqrt(power))` using an integer Newton-Raphson algorithm (20 iterations).

---

### Error Code Reference

| Constant | Code | Description |
|---|---|---|
| ERR-NOT-AUTHORIZED | u100 | Caller is not permitted to perform this action |
| ERR-ALREADY-STAKED | u101 | Caller already has an active escrow position |
| ERR-NO-STAKE | u102 | Caller has no escrow position |
| ERR-LOCK-NOT-EXPIRED | u103 | Lock period has not yet ended |
| ERR-PROPOSAL-NOT-FOUND | u104 | Proposal ID does not exist |
| ERR-PROPOSAL-NOT-ACTIVE | u105 | Proposal is not in an active voting state |
| ERR-ALREADY-VOTED | u106 | Caller has already voted on this proposal |
| ERR-INSUFFICIENT-POWER | u107 | Caller's veQV balance is insufficient for the requested vote cost |
| ERR-INVALID-AMOUNT | u108 | Amount or vote count is below the minimum |
| ERR-INVALID-DURATION | u109 | Lock duration is out of bounds |
| ERR-PROPOSAL-STILL-ACTIVE | u110 | Voting window has not yet closed |
| ERR-INVALID-OPTION | u111 | Vote option must be 0, 1, or 2 |
| ERR-QUORUM-NOT-MET | u112 | Total power spent on the proposal is below the quorum threshold |

---

## Deployment Guide

### Local Development (Devnet)

1. Start the local Clarinet environment:

```bash
cd QuadVote_contract
clarinet integrate
```

This launches a local Stacks devnet with pre-funded wallets defined in `settings/Devnet.toml`.

2. Open the Clarinet console for interactive testing:

```bash
clarinet console
```

3. Run the test suite:

```bash
npm test
```

### Testnet Deployment

1. Ensure your deployer wallet is funded with testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. The deployment plan will be generated and confirmed in `deployments/`. Verify the contract address on the [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Ensure the deployer wallet holds sufficient STX to cover the deployment fee.

2. Generate and review the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated deployment plan carefully before applying.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Verify the deployed contract on the [Hiro Explorer (Mainnet)](https://explorer.hiro.so/).

### Post-Deployment Verification

After deployment, verify the contract is functioning correctly by calling a read-only function:

```bash
# Replace <contract-address> with the deployer's STX address
stx call_read_only_contract_func \
  <contract-address> QuadVote get-proposal-count \
  --testnet
```

---

## Running Tests

The test suite uses the Clarinet JavaScript SDK with Vitest.

```bash
cd QuadVote_contract
npm install
npm test
```

To run tests with watch mode:

```bash
npm test -- --watch
```

To run tests with coverage reporting (if configured):

```bash
npm test -- --coverage
```

Test files are located in `QuadVote_contract/tests/`. The `simnet` global provided by the Clarinet SDK allows direct function calls, block advancement, and state inspection without deploying to a live network.

---

## Security Notes

### Design Assumptions

- **Single escrow per principal:** The contract enforces one active escrow position per address. Users must unstake before re-staking with different parameters (except via `extend-lock`).
- **STX as collateral:** The current implementation uses native STX transfers (`stx-transfer?`) as the staked asset. In a production deployment integrating an external governance token, replace the STX transfer with a SIP-010 fungible token transfer.
- **veQV is non-transferable by design intent:** Although veQV is a Clarity fungible token and technically transferable unless transfer restrictions are added, the governance model assumes veQV balances reflect committed stake. Any integration should evaluate whether to restrict transfers.

### Known Limitations

- **No re-staking before lock expiry:** A staker cannot increase their staked amount without unstaking first (after lock expiry). Only the lock duration can be extended.
- **Immutable quorum and voting window:** The `QUORUM-THRESHOLD` and `VOTING-WINDOW` constants are fixed at deployment. Protocol upgrades require redeployment of the contract.
- **No on-chain execution of passed proposals:** `finalize-proposal` records the outcome on-chain but does not execute any downstream actions. Governance executors must observe the finalized state off-chain or via an integrated executor contract.
- **Integer arithmetic:** All arithmetic uses Clarity's unsigned integer arithmetic. Voting power calculations use fixed-point scaling (multiplier * 100) to preserve two decimal places of precision within integer division constraints.

### Security Considerations

- The contract owner (`CONTRACT-OWNER`) is set to the deployer's `tx-sender` at deployment but is not used for any privileged operations in the current implementation. All governance actions are permissionless within the rules encoded in the contract.
- The Newton-Raphson integer square root used in `isqrt` and `max-votes-for-power` is unrolled to 20 iterations without recursion, avoiding Clarity's recursion restrictions and ensuring predictable execution cost.
- Proposal finalization is idempotent-guarded: the `executed` flag prevents double-finalization.
- Vote receipts prevent double-voting per (proposal, voter) pair by checking for an existing receipt before recording a new one.
- The quadratic cost model means a voter must hold at least 1 veQV to cast any vote, and the cost grows non-linearly, making vote accumulation by a single party significantly more expensive as influence increases.

---

## License

See the repository for license information.
