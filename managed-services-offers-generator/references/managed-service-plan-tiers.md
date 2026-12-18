# Managed Service Plan Tiers

`oplshop:managedServicePlanTier`'s value is the only signal `OPLSHOP.DBA.managed_service_product_for_tier()`
(opl-shop) and `commission_handler.py` (virtuoso-opentofu-aws control plane) use to
decide `single_server` vs `rdf_cluster` provisioning. Shop's own inference rule is
"starts with `Clus`" — keep every rdf_cluster tier string within that shape.

As of 2026-12-18 (cross-check this against `commission_handler.py`'s
`VALID_SINGLE_SERVER_TIERS`/`VALID_RDF_CLUSTER_TIERS` before relying on it for a
real offer — these lists live in the control-plane repo, not here, and can change
independently of this skill):

## single_server (lowercase words)

- `developer`
- `starter`
- `professional`
- `business`
- `enterprise`
- `enterprise_plus`
- `enterprise_ultra`
- `enterprise_max`

## rdf_cluster (`Clus*` PascalCase)

- `ClusStart`
- `ClusPro`
- `ClusBiz`
- `ClusEnt`
- `ClusUltra`
- `ClusMax`

## Known discrepancy

The already-shipped `ManagedServiceOffers-DevPlan-us-east-1.ttl` uses the tier
string `DevPlan`, which is **not** in either list above — it was a Shop-side
display tier chosen before the control plane's exact tier strings were pinned
down. Confirm the real tier string with whoever owns `commission_handler.py`
before generating any further tiers; do not assume `DevPlan` maps to
`developer` without checking the live Lambda code. A mismatch here is silent:
Shop will sell the offer and accept the purchase; AWS will reject the tier
value when `/commission` is finally called, and `commission_managed_services_post_payment()`'s
continue-handler logs that failure non-fatally rather than surfacing it to the
buyer or blocking the rest of the purchase.
