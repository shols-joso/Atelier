# Atelier

**Version:** 1.0.0
**Network:** Stacks (Clarity)

Atelier is an on-chain artwork authentication and provenance protocol. It provides a single, tamper-resistant record for every piece of art: who made it, who owns it now, every hand it has passed through, every exhibition it has appeared in, and every restoration it has undergone. All records are anchored to Stacks block height, giving collectors, institutions, and the public an auditable, permanent history.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Error Reference](#error-reference)
- [Contract Functions](#contract-functions)
  - [Authenticator Management](#authenticator-management)
  - [Artwork Registration](#artwork-registration)
  - [Authentication](#authentication)
  - [Ownership Transfer](#ownership-transfer)
  - [Exhibition Records](#exhibition-records)
  - [Restoration Records](#restoration-records)
  - [Read-Only Queries](#read-only-queries)
- [Data Structures](#data-structures)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Access Control Summary](#access-control-summary)
- [License](#license)

---

## Features

- **Artwork Registration** — Register physical or digital artworks with full descriptive metadata and an optional off-chain metadata URI.
- **Expert Authentication** — A curated registry of approved authenticators (art experts or institutions) can certify artworks and attach certificate URIs.
- **Two-Step Ownership Transfer** — Transfers require both a proposal from the current owner and an explicit acceptance from the recipient, preventing accidental or forced transfers.
- **Immutable Ownership Chain** — Every transfer, including the genesis registration, is written to a permanent ownership-history ledger indexed per artwork.
- **Exhibition History** — Owners, authenticators, and the contract owner can log venues, curators, locations, and date ranges for every exhibition.
- **Restoration Records** — Detailed conservation records including the restorer, institution, work performed, and a link to the full restoration report.
- **Provenance Summary** — A single read call returns the complete provenance snapshot for any artwork: core record, authentication certificate, pending transfer, and all counts.
- **Paginated Index Lookups** — Ownership history, exhibitions, and restorations are all index-addressable, enabling pagination without off-chain databases.
- **Artwork Locking** — Artworks are automatically locked during a pending transfer and unlocked on acceptance or cancellation, preventing concurrent modifications.

---

## Architecture Overview

```
CONTRACT-OWNER
    |
    +-- manages --> authenticators (approved experts / institutions)
                         |
                         +-- authenticate-artwork
                         +-- update-authentication
                         +-- record-exhibition
                         +-- record-restoration

tx-sender (registrant / current-owner)
    |
    +-- register-artwork
    +-- update-metadata-uri
    +-- propose-transfer  -->  pending-transfers  -->  accept-transfer (recipient)
    +-- cancel-transfer
    +-- record-exhibition
    +-- record-restoration
```

State is stored in eight data maps:

| Map | Key | Purpose |
|---|---|---|
| `authenticators` | principal | Registry of approved art experts |
| `artworks` | artwork-id | Core artwork record |
| `authentications` | artwork-id | Authentication certificates |
| `ownership-history` | transfer-id | Complete transfer ledger |
| `artwork-transfer-index` | artwork-id + index | Per-artwork transfer pagination |
| `pending-transfers` | artwork-id | Active two-step transfer proposals |
| `exhibitions` | exhibition-id | Exhibition records |
| `artwork-exhibition-index` | artwork-id + index | Per-artwork exhibition pagination |
| `artwork-exhibition-count` | artwork-id | Exhibition count per artwork |
| `restorations` | restoration-id | Restoration/conservation records |
| `artwork-restoration-index` | artwork-id + index | Per-artwork restoration pagination |
| `artwork-restoration-count` | artwork-id | Restoration count per artwork |

---

## Error Reference

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | u100 | Caller does not have the required role |
| `ERR-ARTWORK-NOT-FOUND` | u101 | No artwork exists for the given ID |
| `ERR-ARTWORK-EXISTS` | u102 | Reserved for duplicate detection |
| `ERR-NOT-OWNER` | u103 | Caller is not the current artwork owner |
| `ERR-INVALID-INPUT` | u104 | A required string was empty or a value was zero |
| `ERR-ALREADY-AUTHENTICATED` | u105 | Artwork has already been authenticated |
| `ERR-NOT-AUTHENTICATED` | u106 | Artwork has not been authenticated yet |
| `ERR-TRANSFER-PENDING` | u107 | A transfer is already in progress |
| `ERR-NO-PENDING-TRANSFER` | u108 | No pending transfer found for this artwork |
| `ERR-WRONG-RECIPIENT` | u109 | Caller is not the proposed transfer recipient |
| `ERR-AUTHENTICATOR-EXISTS` | u110 | Authenticator principal already registered |
| `ERR-AUTHENTICATOR-UNKNOWN` | u111 | Authenticator principal not found |
| `ERR-ARTWORK-LOCKED` | u112 | Artwork is locked due to a pending transfer |

---

## Contract Functions

### Authenticator Management

Only the contract deployer (`CONTRACT-OWNER`) may call these functions.

---

#### `add-authenticator`

Registers a new authenticator and marks them as active.

| Parameter | Type | Description |
|---|---|---|
| `authenticator` | `principal` | Stacks address of the expert or institution |
| `name` | `string-ascii 64` | Human-readable name for the authenticator |

**Returns:** `(ok principal)` — the registered authenticator address.

**Errors:** `ERR-NOT-AUTHORIZED`, `ERR-INVALID-INPUT` (empty name), `ERR-AUTHENTICATOR-EXISTS`

---

#### `deactivate-authenticator`

Marks an existing authenticator as inactive. The record is preserved but the principal can no longer authenticate artworks or record exhibitions/restorations.

| Parameter | Type | Description |
|---|---|---|
| `authenticator` | `principal` | Address of the authenticator to deactivate |

**Returns:** `(ok principal)`

**Errors:** `ERR-NOT-AUTHORIZED`, `ERR-AUTHENTICATOR-UNKNOWN`

---

#### `reactivate-authenticator`

Restores an inactive authenticator to active status.

| Parameter | Type | Description |
|---|---|---|
| `authenticator` | `principal` | Address of the authenticator to reactivate |

**Returns:** `(ok principal)`

**Errors:** `ERR-NOT-AUTHORIZED`, `ERR-AUTHENTICATOR-UNKNOWN`

---

### Artwork Registration

---

#### `register-artwork`

Creates a new artwork record. The caller becomes both the `creator` and `current-owner`. A genesis entry is automatically written to `ownership-history` (transfer index 0) to start the provenance chain.

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 64` | Title of the artwork |
| `artist` | `string-ascii 64` | Name of the artist |
| `year-created` | `uint` | Year the work was created (must be > 0) |
| `medium` | `string-ascii 64` | Medium (e.g., "Oil on canvas") |
| `dimensions` | `string-ascii 64` | Physical or digital dimensions |
| `description` | `string-ascii 256` | Free-text description |
| `metadata-uri` | `string-ascii 256` | URI pointing to extended off-chain metadata |

**Returns:** `(ok uint)` — the new artwork ID.

**Errors:** `ERR-INVALID-INPUT` (empty title, empty artist, or zero year)

---

#### `update-metadata-uri`

Replaces the off-chain metadata URI for an artwork. The artwork must not be locked.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork to update |
| `new-uri` | `string-ascii 256` | New metadata URI |

**Returns:** `(ok uint)` — the artwork ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-OWNER`, `ERR-ARTWORK-LOCKED`, `ERR-INVALID-INPUT`

---

### Authentication

---

#### `authenticate-artwork`

Issues an initial authentication certificate for an artwork. Only callable by an active authenticator. An artwork can only be authenticated once through this function; use `update-authentication` for subsequent updates.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork to certify |
| `method` | `string-ascii 64` | Authentication method (e.g., "UV examination", "Provenance research") |
| `certificate-uri` | `string-ascii 256` | URI pointing to the full certificate document |
| `notes` | `string-ascii 256` | Examiner notes |

**Returns:** `(ok uint)` — the artwork ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-ALREADY-AUTHENTICATED`, `ERR-INVALID-INPUT`

---

#### `update-authentication`

Updates the authentication certificate for an already-authenticated artwork. Any active authenticator may call this (not necessarily the original one).

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |
| `method` | `string-ascii 64` | Updated authentication method |
| `certificate-uri` | `string-ascii 256` | New certificate URI |
| `notes` | `string-ascii 256` | Updated notes |

**Returns:** `(ok uint)` — the artwork ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-NOT-AUTHENTICATED`, `ERR-INVALID-INPUT`

---

### Ownership Transfer

Transfers are two-step: the current owner proposes, and the intended recipient explicitly accepts. This eliminates mis-sent transfers and provides a clear on-chain record of consent.

---

#### `propose-transfer`

Step 1. Locks the artwork and creates a pending transfer record. The caller must be the current owner, and the proposed new owner must be a different principal.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork to transfer |
| `new-owner` | `principal` | Intended recipient |
| `sale-price` | `uint` | Sale price in microSTX (0 if gifted) |
| `notes` | `string-ascii 256` | Transaction notes (e.g., auction house, invoice reference) |

**Returns:** `(ok uint)` — the pending transfer ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-OWNER`, `ERR-ARTWORK-LOCKED`, `ERR-INVALID-INPUT` (self-transfer)

---

#### `accept-transfer`

Step 2. Called by the proposed recipient to finalise the transfer. Updates `current-owner`, unlocks the artwork, records the transfer in `ownership-history`, and removes the pending-transfer record.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork being transferred |

**Returns:** `(ok uint)` — the completed transfer ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NO-PENDING-TRANSFER`, `ERR-WRONG-RECIPIENT`

---

#### `cancel-transfer`

Cancels a pending transfer and unlocks the artwork. Either the proposing owner or the proposed recipient may cancel.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `(ok uint)` — the artwork ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NO-PENDING-TRANSFER`, `ERR-NOT-AUTHORIZED`

---

### Exhibition Records

Exhibitions may be recorded by the current owner, any active authenticator, or the contract owner.

---

#### `record-exhibition`

Logs an exhibition event for an artwork.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the exhibited artwork |
| `venue` | `string-ascii 128` | Name of the exhibiting venue |
| `location` | `string-ascii 128` | City, country, or full address of the venue |
| `curator` | `string-ascii 64` | Name of the responsible curator |
| `start-block` | `uint` | Stacks block height at which the exhibition started |
| `end-block` | `uint` | Stacks block height at which the exhibition ended (0 if ongoing) |
| `notes` | `string-ascii 256` | Additional notes |

**Returns:** `(ok uint)` — the new exhibition ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-INPUT` (empty venue or zero start-block)

---

### Restoration Records

Restoration records may be logged by the current owner, any active authenticator, or the contract owner.

---

#### `record-restoration`

Logs a conservation or restoration event for an artwork.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the restored artwork |
| `restorer` | `string-ascii 64` | Name of the conservator or restorer |
| `institution` | `string-ascii 128` | Institution where the work was performed |
| `work-performed` | `string-ascii 256` | Description of the conservation work |
| `start-block` | `uint` | Stacks block height at which the restoration started |
| `end-block` | `uint` | Stacks block height at which the restoration ended (0 if ongoing) |
| `report-uri` | `string-ascii 256` | URI linking to the full conservation report |

**Returns:** `(ok uint)` — the new restoration ID.

**Errors:** `ERR-ARTWORK-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-INPUT` (empty restorer, empty work-performed, or zero start-block)

---

### Read-Only Queries

All read-only functions are free to call and do not require a signed transaction.

---

#### `get-artwork`

Returns the full core record for an artwork, or `none` if not found.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `(optional { title, artist, year-created, medium, dimensions, description, metadata-uri, creator, current-owner, authenticated, locked, registered-at, total-transfers })`

---

#### `get-authentication`

Returns the authentication certificate for an artwork, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `(optional { authenticator, method, certificate-uri, notes, authenticated-at })`

---

#### `get-pending-transfer`

Returns the active pending transfer for an artwork, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `(optional { transfer-id, from-owner, proposed-owner, sale-price, notes, proposed-at })`

---

#### `get-authenticator-info`

Returns registration info for an authenticator principal, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `authenticator` | `principal` | Principal address to look up |

**Returns:** `(optional { name, active, added-at })`

---

#### `get-exhibition`

Returns a single exhibition record by its global exhibition ID, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `exhibition-id` | `uint` | Global exhibition ID |

**Returns:** `(optional { artwork-id, venue, location, curator, start-block, end-block, notes, recorded-by, recorded-at })`

---

#### `get-restoration`

Returns a single restoration record by its global restoration ID, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `restoration-id` | `uint` | Global restoration ID |

**Returns:** `(optional { artwork-id, restorer, institution, work-performed, start-block, end-block, report-uri, recorded-by, recorded-at })`

---

#### `get-transfer-record`

Returns a single ownership-history entry by its global transfer ID, or `none`.

| Parameter | Type | Description |
|---|---|---|
| `transfer-id` | `uint` | Global transfer ID |

**Returns:** `(optional { artwork-id, from-owner, to-owner, sale-price, notes, transferred-at })`

---

#### `get-exhibition-count`

Returns the total number of exhibitions recorded for an artwork.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `uint`

---

#### `get-restoration-count`

Returns the total number of restoration records for an artwork.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:** `uint`

---

#### `get-exhibition-at-index`

Returns the exhibition record at a specific index in an artwork's exhibition history. Index 0 is the first exhibition recorded.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |
| `index` | `uint` | Zero-based position in the exhibition list |

**Returns:** `(optional { ... })` — full exhibition record, or `none`

---

#### `get-restoration-at-index`

Returns the restoration record at a specific index in an artwork's restoration history.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |
| `index` | `uint` | Zero-based position in the restoration list |

**Returns:** `(optional { ... })` — full restoration record, or `none`

---

#### `get-transfer-at-index`

Returns the ownership-history entry at a specific index in an artwork's transfer chain. Index 0 is always the genesis registration entry.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |
| `index` | `uint` | Zero-based position in the transfer chain |

**Returns:** `(optional { ... })` — full transfer record, or `none`

---

#### `get-total-artworks`

Returns the total number of artworks registered in the contract.

**Returns:** `uint`

---

#### `get-total-exhibitions`

Returns the total number of exhibition records across all artworks.

**Returns:** `uint`

---

#### `get-total-restorations`

Returns the total number of restoration records across all artworks.

**Returns:** `uint`

---

#### `get-total-transfers`

Returns the total number of ownership-history entries (including genesis entries) across all artworks.

**Returns:** `uint`

---

#### `is-active-authenticator`

Returns `true` if the given principal is a currently active authenticator.

| Parameter | Type | Description |
|---|---|---|
| `who` | `principal` | Principal to check |

**Returns:** `bool`

---

#### `get-provenance-summary`

Returns a consolidated provenance snapshot for an artwork in a single call. Includes the core artwork record, its authentication certificate (if any), any pending transfer, and counts for exhibitions, restorations, and transfers.

| Parameter | Type | Description |
|---|---|---|
| `artwork-id` | `uint` | ID of the artwork |

**Returns:**

```
(optional {
  artwork:           { ... },
  authentication:    (optional { ... }),
  pending-transfer:  (optional { ... }),
  exhibition-count:  uint,
  restoration-count: uint,
  transfer-count:    uint
})
```

---

## Data Structures

### Artwork Record

```
{
  title:           string-ascii 64,
  artist:          string-ascii 64,
  year-created:    uint,
  medium:          string-ascii 64,
  dimensions:      string-ascii 64,
  description:     string-ascii 256,
  metadata-uri:    string-ascii 256,
  creator:         principal,
  current-owner:   principal,
  authenticated:   bool,
  locked:          bool,
  registered-at:   uint,   ;; block height
  total-transfers: uint
}
```

### Authentication Certificate

```
{
  authenticator:    principal,
  method:           string-ascii 64,
  certificate-uri:  string-ascii 256,
  notes:            string-ascii 256,
  authenticated-at: uint    ;; block height
}
```

### Ownership History Entry

```
{
  artwork-id:     uint,
  from-owner:     principal,
  to-owner:       principal,
  sale-price:     uint,
  notes:          string-ascii 256,
  transferred-at: uint    ;; block height
}
```

### Exhibition Record

```
{
  artwork-id:  uint,
  venue:       string-ascii 128,
  location:    string-ascii 128,
  curator:     string-ascii 64,
  start-block: uint,
  end-block:   uint,
  notes:       string-ascii 256,
  recorded-by: principal,
  recorded-at: uint
}
```

### Restoration Record

```
{
  artwork-id:     uint,
  restorer:       string-ascii 64,
  institution:    string-ascii 128,
  work-performed: string-ascii 256,
  start-block:    uint,
  end-block:      uint,
  report-uri:     string-ascii 256,
  recorded-by:    principal,
  recorded-at:    uint
}
```

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) >= 18 (for the Clarinet CLI via npm) or install the Clarinet binary directly
- [Clarinet](https://github.com/hirosystems/clarinet) >= 2.0

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / Windows (via npm)**

```bash
npm install -g @hirosystems/clarinet
```

**Verify installation**

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <repository-url>
cd atelier
clarinet check
```

`clarinet check` parses all Clarity files and reports any syntax errors. A clean run produces no output.

---

## Testing

Clarinet provides a Deno-based test runner. Tests live in the `tests/` directory.

**Run all tests**

```bash
clarinet test
```

**Run a specific test file**

```bash
clarinet test tests/atelier_test.ts
```

**Launch an interactive REPL**

The REPL is useful for manually calling contract functions during development.

```bash
clarinet console
```

Inside the REPL you can call any public or read-only function:

```clarity
(contract-call? .atelier register-artwork "Starry Night" "Vincent van Gogh" u1889 "Oil on canvas" "73.7 x 92.1 cm" "Post-Impressionist oil painting" "ipfs://...")
(contract-call? .atelier get-provenance-summary u1)
```

---

## Deployment

### Testnet Deployment

1. **Create or import a Stacks wallet** funded with testnet STX from the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. **Configure your deployment account** in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty-four word seed phrase here"
```

3. **Generate a deployment plan:**

```bash
clarinet deployments generate --testnet --low-cost
```

This writes a deployment plan to `deployments/default.testnet-plan.yaml`.

4. **Review the plan**, then apply it:

```bash
clarinet deployments apply --testnet
```

5. **Confirm deployment** by searching the contract address on [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

---

### Mainnet Deployment

1. **Fund your deployer wallet** with real STX to cover transaction fees.

2. **Generate the mainnet deployment plan:**

```bash
clarinet deployments generate --mainnet
```

3. **Review the generated plan** at `deployments/default.mainnet-plan.yaml`. Confirm the contract name, deployer address, and estimated fee.

4. **Apply the deployment:**

```bash
clarinet deployments apply --mainnet
```

5. **Post-deployment steps:**

   - Call `add-authenticator` for each trusted art expert or institution, passing their Stacks principal and a display name.
   - Verify the contract on [Hiro Explorer (Mainnet)](https://explorer.hiro.so/).
   - Store the deployed contract address for use in any front-end or integration.

---

## Access Control Summary

| Action | Contract Owner | Active Authenticator | Current Artwork Owner | Proposed Recipient |
|---|:---:|:---:|:---:|:---:|
| `add-authenticator` | Yes | No | No | No |
| `deactivate-authenticator` | Yes | No | No | No |
| `reactivate-authenticator` | Yes | No | No | No |
| `register-artwork` | Any | Any | Any | Any |
| `update-metadata-uri` | No | No | Yes | No |
| `authenticate-artwork` | No | Yes | No | No |
| `update-authentication` | No | Yes | No | No |
| `propose-transfer` | No | No | Yes | No |
| `accept-transfer` | No | No | No | Yes |
| `cancel-transfer` | No | No | Yes | Yes |
| `record-exhibition` | Yes | Yes | Yes | No |
| `record-restoration` | Yes | Yes | Yes | No |

---

## License

This project is released under the MIT License. See `LICENSE` for full terms.