# Merchandise code existence audit — 2026-12-10

Scope: storefront and shared catalog API, buyer bag/order paths, supplier submission workspace and overview, administrator navigation, plus inspected finance, reports and product publication pages. Static review; browser behavior and all routes have not been exhaustively tested.

## Removed or relocated
- Public product count and operational banner: no customer action requires total catalog inventory. The server computes pagination but returns pageCount and canSort rather than exact aggregate count. It no longer sends category counts, collection facets or exact stock quantities to public visitors. A short Catalog preview indicator remains for wholly simulated results; mixed results retain item-level preview identification. Product details and checkout retain truthful simulation and image disclosures.
- Legacy alternative storefront within CustomerCatalog: now only renders authoritative account bag. Removed unused search, pagination, second catalog RPC, bagView branching and local browser bag recovery panel. Existing local storage was not erased, and no database carts were altered.
- Supplier Purchase Orders and Projects placeholder tabs: removed both the route rendering branch and profile strings/type fields. Old activity URL redirects to real submissions. These operational workflows still need implementation; removal is not completion.
- Removed irrelevant creator-role exception from merchandise supplier qualification checks. Supplier overview shows supply work only after verification; account type and login email panel removed as redundant.
- Product releases moved from supplier conversation actions into main Products navigation. Project briefs moved into supplier-specific navigation. Orders and Products added to admin overview so the actual operational roles are represented.
- Skeleton matches square grid without deleted banner. Search result refresh remains based on direct server fetch and cancellation.

## Keep and why
- Real order price, purchase limit, stock and payment validation: necessary for correct retail operations.
- Simulated payment and SKU distinctions in persisted records: necessary to prevent financial and inventory misrepresentation. No production record, audit log, role or payment safeguard was removed.
- Supplier invitations, qualification, version history, project briefs, finance release, reconciliation, reports: legitimate parts of the business process. Do not remove simply because they are complex.
- Product illustration disclosure at details and for mixed imagery: necessary for evaluating whether the image is a photo.

## Outstanding defects
- Actual purchase order/delivery/acceptance interface for suppliers and procurement staff: current supplier UI ends with submissions. Database simulation functions exist but the full human workflow must be surfaced and verified.
- Product detail's signed-in action returns to search rather than enabling purchase at the decision point.
- Product release list embeds repeated media approval forms, better as dedicated product management view.
- Reporting, account management, and other legacy routes need deeper review against each role; not certified complete.
- Actual product media remains illustration-heavy; different products can share similar mockup geometry.
- Need live desktop/mobile, keyboard, authentication and full business-process QA; verify current Vercel build.
