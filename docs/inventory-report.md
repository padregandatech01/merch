# Warehouse inventory

Department admins can inspect a closed Manila day under Inventory. Select a measure, choose product or warehouse rows, or select both filters. Clicking a heading focuses that member. Missing combinations and unverified carrying values display as unavailable. Stock balances apply to a single day. Dates cannot be summed.

A trusted warehouse integration calls `merch_analytics.load_inventory_day` after reconciling the owned-stock movement ledger, physical allocations and valuation evidence. Supply the exact SKU, location and day, immutable run, manifest and review references, plus opening, received, removed and verified closing units. The loader validates unit conservation and calculates eligible reserved and available quantities. Include only verified held and paid warehouse allocations. Dispatched stock, expired holds and supplier-owned rejects stay outside their respective buckets. A null carrying value means unavailable.

Begin each SKU/location/day at revision 1. An identical retry of the latest load is idempotent. Submit corrections as the next complete revision. The report selects the latest replacement for each key. Missing days stay unavailable until a qualified source loads them. This interface currently requires a trusted database loader. Source warehouse movement capture, automated extraction and central release require further implementation.

Buyer bags persist per signed-in buyer in the department database. Stock and current price are checked on each addition and competing edits require a refresh. A saved bag records purchase intent. Reservation, confirmed payment, delivery and sales recognition are subsequent workflows.
