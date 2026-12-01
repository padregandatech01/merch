# Merchandise physical orders

Buyers use Shop → Bag → Checkout to review their address, approved carrier fee and PHP total. The buyer's confirmation fixes the order lines and prices and reserves actual accepted stock at the shipping warehouse. Orders shows the original receipt, tracking, quantities still owed, item-level help requests and confirmed refunds. The same order can reopen its existing provider session while its unpaid hold is valid.

## Launch inputs

Procurement and Finance must provide the contracted carrier and PayMongo configuration, approved Philippine postal coverage and fees, warehouse, validity window and quantity limits. Trusted local operators register these in `merch_orders.shipping_rates`. Match each listing's exact publication and price in `offer_terms`, including the item price before sales tax. Load verified landed unit costs per original lot into `lot_cost`. A missing cost keeps delivery profit unavailable. Warehouse integrates verified receipts through the existing stock ledger. With overlapping or absent coverage the cart cannot receive a quote.

The server opens payment only when the configured adapter is ready for the current environment. A confirmed order receives a 15-minute unpaid hold. Lots allocate oldest eligible accepted stock first. The expiry job releases unpaid units each minute. The signed provider callback matches the original order, actual charge, currency, amount and provider. An exact replay has one effect. A late confirmation rechecks stock. An unfulfillable paid order enters refund due. Extra charges and mismatches remain visible as payment cases.

## Warehouse and returns

Staff open Orders and the exact paid order. A current `warehouse_delegations` entry grants a department admin warehouse-event entry for that location. A dispatch supplies actual carrier tracking. Delivery and failed delivery reference the original dispatch and exact quantity. Reviewed cancellation releases only unshipped paid units. Inspected physically received returns enter quarantine. A distinct resale decision releases eligible units. Carrier and warehouse integrations can post verified evidence using the service-only fulfillment RPC. Corrections to closed stock history require reviewed restatement.

Customer service records cancellation, delivery and return cases per line. Check ownership, applicable return terms, inspected units and prior remedy before deciding. Record actual resolution using `merch_close_remedy`. Finance registers approved earned-item credits separately from confirmed cash refunds. Credits reduce the value of delivered goods only. The trusted payment operator first obtains the required independent Finance decision and higher authority where the amount or dispute requires it, then settles through the original route and matches the provider evidence in `merch_confirm_refund`. The system records confirmed external refunds. It does not send refund instructions to a provider.

Use `delivered_lines`, `item_credits`, `cost_reversals` and `refund_lines` for departmental reconciliation. Private addresses and buyer identities remain in Merchandise. All financial and warehouse posting interfaces require actual evidence. A reviewed inventory day cannot be silently overwritten to accommodate late source movements.
