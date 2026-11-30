# Warehouse inventory

Department admins can inspect a closed Manila day under Inventory. Select a measure, choose product or warehouse rows, or select both filters. Clicking a heading focuses that member. Missing combinations and unverified carrying values display as unavailable. Stock balances apply to a single day. Dates cannot be summed.

A trusted warehouse integration calls `merch_analytics.load_inventory_day` after reconciling the owned-stock movement ledger, physical allocations and valuation evidence. Supply the exact SKU, location and day, immutable run, manifest and review references, plus opening, received, removed and verified closing units. The loader validates unit conservation and calculates eligible reserved and available quantities. Include only verified held and paid warehouse allocations. Dispatched stock, expired holds and supplier-owned rejects stay outside their respective buckets. A null carrying value means unavailable.

Begin each SKU/location/day at revision 1. An identical retry of the latest load is idempotent. Submit corrections as the next complete revision. The report selects the latest replacement for each key. Missing days stay unavailable until a qualified source loads them. The warehouse close workflow below loads this mart automatically. HQ release requires separate authority.

Buyer bags persist per signed-in buyer in the department database. Stock and current price are checked on each addition and competing edits require a refresh. A saved bag records purchase intent. Reservation, confirmed payment, delivery and sales recognition are subsequent workflows.

## Posting verified stock evidence

The server-only RPC `merch_record_stock_evidence(p_type, p_record)` accepts three record types through a service credential held by the warehouse integration. Keep verified source records in the department. A trusted source verifies actual inspection, ownership and authority before sending any evidence. Customer and supplier sessions have no write access.

| Type | Required fields and processing |
| --- | --- |
| `lot` | Send the immutable lot ID, SKU, warehouse, acquisition path (wholesale or manufactured), contract, independent inspection line, ownership and eligibility references, accepted and owned-quarantine quantities, and actual acceptance timestamp. Eligibility evidence is required for any accepted saleable units. Intake posts one opening receipt for the owned portion. |
| `movement` | Send the immutable event reference, lot ID, movement kind, occurrence time, authority reference and positive unit quantity. Post actual quarantine movements, holds, releases, payment commitments, dispatches, approved losses or inspected physical returns. Returned units initially enter quarantine. The source must verify the exact allocation, payment or dispatch record before posting. |
| `close` | Send SKU, warehouse, closed Manila day, unique reconciliation and coverage references, independently counted closing owned, quarantine, unpaid-held and paid-allocated units, and optional carrying value in PHP centavos paired with its cost-basis reference. Acceptance, extraction and mart publication commit together after the independently supplied balances match the movement ledger. |

Use the exact snake-case fields declared in the migration. Retries reuse the source identity and original payload. Conflicting payloads fail. The ledger rejects negative buckets, backdated entries before later lot movements and edits to closed history. Reviewed historical restatements use the versioned mart loader. A missing completeness attestation leaves the day unavailable. Posting ledger evidence does not authorize sales listings, originate a buyer reservation or trigger payment.

## Approved HQ transfer

One PA06-R2 partition contains the entire merchandise department's SKU and warehouse balances for one closed Manila day. Inventory is confidential. A local report alone gives HQ no release authority.

1. A department reviewer verifies complete SKU and warehouse coverage against an independently reviewed census, including zero-balance locations. Register the sorted manifest of `sku_id`, `warehouse_id`, and local snapshot `revision` in `merch_analytics.inventory_export_review`, along with the source cutoff, scope and disclosure evidence, coverage, and new positive day revision. Order keys by UTF-8 byte order. A reviewed empty day may use `no_data`. A reviewed `withheld` packet exposes only safe envelope metadata.
2. An authorized department steward reviews `merch_analytics.prepare_inventory_export(day)`. An incomplete manifest yields SQL NULL. For an approved transfer record the SHA-256 hex digest over UTF-8 PostgreSQL JSONB text in `inventory_export_permission` together with the exact revision, HQ audience, purpose, source decision, and validity window. Record withdrawal in `revoked_at`. Preparation and permission registration use privileged local workflows.
3. The trusted transfer login uses the NOLOGIN group role `merch_transfer_reader`. Its only department data privilege is executing the approved export function. The HQ transfer client reads `merch_analytics.inventory_export_candidate(day)`. The function validates the manifest, 24-month window, source decision, and digest again. Correcting any snapshot invalidates its previous review. A newer day review supersedes older releases. Central intake independently checks its permission and stages the exact packet. Publication requires HQ review.

The export contains only SKU and warehouse keys and the five approved measures. An unavailable valuation remains null. A stock balance applies to its own day.

The stock explorer opens on available-to-sell units across the latest reviewed closing day. Select **Change question or filters** to update results immediately and inspect on-hand, reserved, quarantined, or carrying value, and to focus a product, location or day. Select a matrix heading to drill to that member, or **All stock** to return to the complete day. **Table layout → Swap rows and columns** preserves the measure and filters. The last authorized result remains visible while a new selection loads. Matrix pagination limits the visible grid. The headline includes all reviewed records in scope, including off-screen cells. An incomplete carrying valuation displays as unavailable.
