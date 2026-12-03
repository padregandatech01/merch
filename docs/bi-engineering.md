# BI & analytics engineering — second branch application
Skill v1.0.0 (2026-12-03). This is an implementation adapter, not a substitute for the complete skill package.

## Decision and data contract
Preserve the locked V1 baseline where not superseded by the selected V2 decisions: https://github.com/hilocarloarmenion03/admin/blob/second/loxada/v2/decisions.md . The latest diary is https://github.com/hilocarloarmenion03/admin/blob/second/loxada/diary.md .
Use the shared OLAP standard on second: https://github.com/hilocarloarmenion03/admin/blob/second/loxada/olap-reporting.md .
Separate operational CRUD and analytics. Define process, grain, dimensions, measure, coverage, authority, source and business date before adding a metric. Manila calendar, PHP centavos, independent department identities. No ads. Do not infer a unique cross-department person from email. HQ receives only approved released aggregates; no raw identity sharing.
Reuse existing migrations, marts, role gates and cube queries. Keep atomic events and periodic balances separate. Ratios recompute from numerator/denominator; distinct counts at their supported grain; inventory and active plans use closing balances, never sum across time.
Provide slice/dice/pivot/drill-up/down and exact authorized drill-through where meaningful. Missing combinations, withheld or unverified periods are unavailable, not zero. Preserve filters on drill and pivot. No fictional data. Validate coverage, duplicates, period boundaries, security and reconciliation. Keep evidence sources, source revisions and release approvals governed by existing operator workflows.
Forecasts: six consecutive verified closed months, compare trailing-three-month baseline to last-month naive baseline on three rolling observations; disclose both MAEs and do not claim predictive accuracy from this small sample. Diagnostic comparison is not causal inference. Prescriptive review is advisory, never a spending approval. No model or invented targets when coverage is missing.

## Release boundary
This change is source-only on second. No live database migration or manual Vercel promotion. Existing branch-linked automatic deployments may occur. Run node --test tests/insights.test.mjs with Node supporting TypeScript stripping, existing repo tests, build, SQL migration tests (where applicable), authenticated report and role-boundary checks before claiming full readiness. No fabricated production records.

## System-specific implementation
Retail stock and commercial workbench. Inventory grain SKU+warehouse+closed Manila day; compare ending balances rather than summing across dates. Commercial facts are delivered sale lines, credits and inspected cost reversals. Monthly delivered units are available only if all days have current reconciled coverage via commercial_covered. Bags and holds are not sales. Preserve 15-minute stock hold and inspected returns. New read-only RPC checks verified department admin; no raw buyer identifiers or order mutation. Admin routes restored from preserved implementations; customer/supplier workspaces remain reset. Validate and apply migration separately before monthly values become available.
