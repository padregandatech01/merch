# Merchandise product specifications — 2026-12-10

## Changes
- Category-specific specifications are defined in `merch_products.category_specs`, keyed to the shared category taxonomy. The supplier field contract returns optional common description, franchise, character, private image evidence reference, and relevant category fields. Existing submissions remain readable; incompatible specifications are rejected in both form parsing and SQL.
- Public detail route `/shop/[productId]` reads `merch_public_product_detail`, a service-role-only invoker RPC with live listing/stock checks. It derives customer-facing fields from the exact procurement source revision linked to published retail terms. Private provenance and image evidence references are not returned. Existing listings without detailed metadata show an honest missing-data state. Actual approved photo uploads and manufacturer brief-specific specifications are not implemented.
- Twelve original fictional classroom wholesale offers (`demo-spec-*`) were created via `supplier_work_save` under eligible demo-only wholesale accounts; each has a matching non-purchasable `school_samples` row. No stock, physical receipts, orders, payment, or actual rights claims were fabricated. Existing demo-concept removal from the buyer UI was preserved.

## Verification
12 new current submitted revisions across 12 category codes; matching apparel size accepted, unrelated capacity rejected. Service-role field contract and live product detail RPC tested. Browser end-to-end and manufacturer flow still require verification. Supabase migrations: `merch_category_specifications_and_public_details`, `merch_school_sample_product_kind`.
