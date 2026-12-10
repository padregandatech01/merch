# Merchandise storefront round 3 — 2026-12-10

## Scope and simulated records
- Added 36 distinct wholesale product offers in addition to the existing 12 demo-spec offers. Used the existing supplier submission, routine commercial procurement, independent review, contract, delivery, acceptance, stock receipt, retail review and publish RPCs for all 48. The original North Pier listing was preserved.
- Result: 49 live listings across 12 categories, 606 available simulated units as of verification. Each SKU starts with school-demo/; all new fixtures have simulated evidence references, not actual inventory, rights, invoices, or spending authorization. Routine budgets were fictional. Transaction-scoped demo delegation changes were restored before commit. No supplier payment was made. Listings expire according to their simulated terms; the existing classroom delivery rate expires Dec 20, 2026.
- Simulated stock is restricted to eligible demo buyers by existing database controls; real payment providers reject school-demo stock. A three-category checkout was tested via existing RPCs and rolled back.

## Storefront
- Shared server query for public and authorized Buyer views, service-role-only with buyer identity validation; category, collection, price range, specification, name/price/newest sorting, counts and pagination operate across the whole matching catalog.
- Responsive 2/3/4/5-column cards, compact category navigation, filter popover, clickable image/title, separate bag and orders, role-aware skeleton and dedicated detail skeleton. Category illustrations are original generated SVG mockups, labeled Illustration; not photographs of actual products.
- Media table binds approved positions to exact retail terms and preserves previous media with retirement timestamps. Supplier photo uploads remain private; authorized review can view them; admin can copy the exact procurement source revision into approved media, or upload/replace a gallery image with rights evidence. Only published media is accessible through the public image route. JPG/PNG/WebP up to 4 MiB. First upload creates a private bucket if absent. Actual photo workflow needs browser verification. No physical product photography was available.
- Classroom checkout uses server-verified cart mode, existing school-demo delivery coverage and payment simulation; no real payment provider is called.

## Migration history
- merch_approved_product_media_and_storefront_facts
- merch_unified_catalog_filters
- merch_staff_approved_photo_replacement
- merch_checkout_mode
- merch_supplier_photo_review_source

## Verification
- All 48 new releases have the procurement chain; live catalog totals checked in database. Filtered apparel size/collection/price query returned one item and page 2 returned 24 items. All 49 active media rows verified.
- The three-category simulated cart and payment succeeded inside a rollback-only database test. Browser, actual image upload, fulfillment through final delivery and financial settlement remain unverified. Production build status should be checked on the latest commit, not inferred from earlier ready deployments.
