# Classroom order fulfillment

QA order 1197a8d5 was paid with a classroom-only warehouse and SKU; no active warehouse delegation, so the UI showed no actions. A narrowly scoped school-only admin check and idempotent dispatch/delivery RPC now handle the existing paid allocation, using ordinary warehouse movement and event functions. No physical shipment, external provider or live warehouse authority. Normal warehouse delegation remains required for other orders. Browser retest pending.
