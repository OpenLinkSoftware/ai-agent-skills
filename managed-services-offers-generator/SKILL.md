---
name: managed-services-offers-generator
description: "Generate RDF Turtle offer/license/price bundles for Virtuoso Managed Service (AWS-hosted, single-server or RDF Cluster) products. Trigger on phrases like 'generate managed service offer', 'create managed service offer bundle', 'make a Virtuoso Managed Service offer', or any request to produce Virtuoso Managed Service offers in Turtle format."
---
# Managed Services Offers Generator

Generate valid RDF Turtle documents containing Virtuoso Managed Service offers — AWS-hosted Virtuoso instances (single-server or RDF Cluster), commissioned automatically on purchase via the Phase 7 Shop/LOAC commissioning adapter (see `OPLSHOP.DBA.commission_managed_services_post_payment()` in opl-shop).

Derived from `resource-access-offers-generator` (per kidehen, community.openlinksw.com topic 6076 post 122), using the live, forum-reviewed `ManagedServiceOffers-DevPlan-us-east-1.ttl` (posts 115/117) as the worked example. Where this skill's established, already-shipped conventions genuinely differ from `resource-access-offers-generator`'s (see IRI Naming Convention below), the shipped convention wins — it is already loaded into hfw's offer cache and should not be broken by this skill.

## Minimum Input Requirements

| Input | Required | Example |
|-------|----------|---------|
| Plan tier | Yes | `DevPlan`, `Starter`, `Professional`, `Startup`, `ClusStart`, `ClusPro`, `ClusBiz`, `ClusEnt`, `ClusUltra`, `ClusMax` |
| AWS region | Yes | `us-east-1` |
| Price | Yes | `99.00` (monthly) or `2388.00` (annual) |
| Billing cadence | Yes — ask explicitly, never infer from price phrasing alone | `month` or `year` |
| Description | Yes | Free text — name/prefLabel/comment/description auto-derived |

There is no "host platform" dimension here (unlike `resource-access-offers-generator`'s URIBurner/ODS-QA/Localhost) — every Managed Service instance is commissioned fresh in AWS at purchase time via Phase 7, so region (not host) is the parameterizing dimension, and the shared Product description (below) is the same regardless of tier/region.

## Plan Tier → Product Mapping (cross-checked against the live AWS control plane)

The tier spelling is the only signal distinguishing `single_server` from `rdf_cluster` — there is no separate TTL predicate for product type. This must match `commission_handler.py`'s own validation exactly, or a real purchase will be accepted by Shop but rejected by `/commission`:

- **single_server** tiers (lowercase words): `developer`, `starter`, `professional`, `business`, `enterprise`, `enterprise_plus`, `enterprise_ultra`, `enterprise_max`
- **rdf_cluster** tiers (`Clus*` PascalCase): `ClusStart`, `ClusPro`, `ClusBiz`, `ClusEnt`, `ClusUltra`, `ClusMax`

The already-shipped `DevPlan` tier in the example TTL is **not** one of these exact strings — it's a Shop-side display tier name. Before generating a new offer, confirm the exact `oplshop:managedServicePlanTier` value with whoever owns `commission_handler.py`'s `VALID_SINGLE_SERVER_TIERS`/`VALID_RDF_CLUSTER_TIERS` (terraform-opentofu-aws repo) rather than guessing a spelling — a tier value Shop accepts but AWS rejects fails silently at commissioning time, not at purchase time, and commissioning failure is logged but non-fatal (see opl-shop's `commission_managed_services_post_payment()`), so a bad tier spelling would not surface as an error anywhere a buyer or operator would notice without checking logs.

## Workflow

1. Elicit, as separate required inputs: plan tier (confirm it's a real `commission_handler.py` tier string, not just a display name), AWS region, price, billing cadence (month/year — ask explicitly), description.
2. Derive name, prefLabel, comment, description from the input description.
3. Load the prompt template from `prompts/managed-service-offer-prompt.md`.
4. Substitute placeholders, generate Turtle.
5. Validate syntax (rdflib), validate SHACL (`scripts/validate-offers-shacl.py`).
6. Run the Post-Generation Checklist below, save to the output location the user specifies for this session, provide loading instructions.

## Document Metadata Block (source:) — gap found in the already-shipped example, fix going forward

`resource-access-offers-generator` requires every generated file to open with a `schema:CreativeWork` block describing the Turtle file itself, with every Offer/License/PriceSpecification's `wdrs:describedby` (here: `powder-s:describedby`, same predicate, different prefix binding in the shipped example) pointing at it. **The shipped `ManagedServiceOffers-DevPlan-us-east-1.ttl` does not do this** — its `powder-s:describedby` points directly at the file's own DAV URL, but nothing in the file types that URL as `schema:CreativeWork`, so it carries no `schema:name`/`author`/`datePublished`/`dateModified`. Going forward, include the block:

```turtle
@prefix source: <http://virtuoso.openlinksw.com/data/turtle/{output-filename}> .

source: a schema:CreativeWork ;
    schema:name "{Document title}" ;
    schema:description "{What this document's offers cover}" ;
    schema:author <http://www.openlinksw.com/#this> ;
    schema:datePublished "{dateTime}"^^xsd:dateTime ;
    schema:dateModified "{dateTime}"^^xsd:dateTime .
```

and point every Offer/License/PriceSpecification's `powder-s:describedby` at `source:` instead of the bare DAV URL. This is a correctness fix for future files, not a reason to touch the already-loaded DevPlan file.

## Entity IRI Naming Convention (the shipped convention — do not change)

Unlike `resource-access-offers-generator`'s `{OfferIdentifier}Offer{host_suffix}#this` pattern, the shipped Managed Service convention prefixes with the type name and suffixes with `-{Tier}-{Region}`:

- Offer: `http://data.openlinksw.com/oplweb/offer/Offer-ManagedService-{Tier}-{Region}#this`
- PriceSpecification: `http://data.openlinksw.com/oplweb/offer-unitprice/ManagedService{Tier}{Region}PriceSpecification#this` (no separators — PascalCase run-together, no host suffix)
- License: `http://data.openlinksw.com/oplweb/license/ManagedServiceLicense-{Tier}-{Region}#this`

`{Tier}` and `{Region}` are used verbatim as given (region keeps its hyphens, e.g. `us-east-1`; tier keeps its own casing, e.g. `DevPlan` or `ClusStart`). This IRI shape is why this skill ships its own SHACL shapes (`shacl/managed-service-offer-shape.ttl`) rather than reusing `resource-access-offers-generator`'s `common-offer-shape.ttl` `sh:pattern` constraints unmodified — those patterns require the literal substring `Offer` to appear with additional characters both before *and* after it in the IRI, which `Offer-ManagedService-{Tier}-{Region}` does not satisfy (there's only one `Offer` occurrence, at the very start).

## Managed Service Product Description Template

One shared Product per deployment model, referenced by every tier/region's License via `opllic:productLicenseOf` — unlike File/Graph/API Access, there's no host-specific sub-resource (Conductor/SPARQL endpoint URLs aren't known until Phase 7 actually commissions the instance, so they can't be baked into the catalog-time Product description):

```turtle
<http://data.openlinksw.com/oplweb/VirtuosoManagedService#this> a schema:Service ;
    schema:name "Virtuoso Managed Service"@en ;
    schema:applicationCategory "Hosted Database Service"@en ;
    schema:applicationSubCategory "Fully-managed Virtuoso Universal Server, hosted on AWS"@en ;
    schema:description """A fully-managed Virtuoso Universal Server instance (single-server) or RDF Cluster, provisioned automatically in AWS on purchase via the Phase 7 commissioning adapter. The buyer receives Conductor and SPARQL endpoint URLs plus a portal claim link once provisioning completes."""@en ;
    schema:provider [
        a schema:Organization ;
        schema:name "OpenLink Software"@en ;
        schema:url <https://www.openlinksw.com/> ;
    ] ;
    schema:url <https://www.openlinksw.com/vspdocs/> .
```

This Product node is identical across every tier and region — do not parameterize it; tier/region live only on the License (`oplshop:managedServicePlanTier`/`oplshop:awsRegion`).

## Auto-Derivation

Reuses `resource-access-offers-generator`'s rules except where noted:

- **name / pref_label / comment / description**: same derivation rules as the base skill.
- **itemOffered**: `schema:itemOffered` on the Offer points at the License, never the Product — same rule, same reason (the shop's detail-population queries read License-only properties).
- **duration**: a `month`-cadence offer gets `opllic:hasDuration <http://data.openlinksw.com/oplweb/license/License-Duration#ongoing-subscription>`; a `year`-cadence offer gets `<http://data.openlinksw.com/oplweb/license/License-Duration#annual>`. **Both are recurring, auto-renewing subscriptions** (per kidehen's forum decision that every Managed Service tier bills recurring, never one-time/perpetual) — the annual tiers (Starter/Professional/Startup/RDF Cluster) are a once-a-year billing cadence, not a one-time term purchase, so they still carry `oplofr:SubscriptionOffer`/`opllic:SubscriptionLicense` and `oplofr:interval "year"`, never `#perpetual`.
- **subscription pricing**: every Managed Service offer is `oplofr:SubscriptionOffer` with `opllic:SubscriptionLicense` on its License — there is no one-time Managed Service tier. `oplofr:interval` is `"month"` (intervalCount `1`) or `"year"` (intervalCount `1`) matching the billing cadence input.
- **potentialAction**: use the production cart URL convention from `resource-access-offers-generator` (`https://shop.openlinksw.com/shop/cart.vsp?command=add&item={percent-encoded Offer IRI}`), as an **IRI**, not a quoted string. The shipped DevPlan example uses a quoted string pointing at `hfw.openlinksw.com` (the test instance) — that was fine for an hfw-local test load, but future files intended for the live shop catalog should follow the base skill's IRI-form, production-domain convention.
- **image**: default `schema:image` on the License to `<https://virtuoso.openlinksw.com/images/OPL-VIRTOFFER-5CON-16CORE.png>` (the shipped convention) unless told otherwise.
- **required License predicates specific to this skill**: `oplshop:managedServicePlanTier "{Tier}"^^xsd:string` and `oplshop:awsRegion "{Region}"^^xsd:string` are mandatory on every Managed Service License — `OPLSHOP.DBA.managed_service_commission_offer()` reads both directly off the License and signals a hard failure if either is missing.
- **license typing**: every Managed Service License is `schema:Product, opllic:ProductLicense, opllic:SubscriptionLicense, opllic:ManagedServiceLicense` — the `opllic:ManagedServiceLicense` type is what `create_licenses_pre_payment()`'s existing skip-branch and `commission_managed_services_post_payment()`'s item filter both key off, so it's load-bearing, not cosmetic.
- **offer typing**: `schema:Offer, oplofr:SubscriptionOffer` plus `oplofr:isMemberOf <http://data.openlinksw.com/oplweb/OfferGroupManagedService#this>`.
- **language tags**: same `@en` rule as the base skill — every `schema:name`/`schema:description`/`schema:comment`/`skos:prefLabel` needs `@en` (this was Kingsley's post-116 correction to the original DevPlan draft, already applied in the shipped file — keep applying it to every new tier/region).
- **validity window**: same rule as the base skill — default both Offer and PriceSpecification `schema:validFrom`/`validThrough` to the file's creation instant and 3 months later, unless told otherwise.

## Post-Generation Checklist

1. Tier string matches a real `commission_handler.py` tier exactly (see Plan Tier → Product Mapping above) — not just a plausible-looking display name.
2. `oplshop:managedServicePlanTier` and `oplshop:awsRegion` both present on the License.
3. Billing cadence → correct Duration IRI (`#ongoing-subscription` for month, `#annual` for year) — never `#perpetual`.
4. `source:` CreativeWork metadata block present, every Offer/License/PriceSpecification's `powder-s:describedby` points at it.
5. `itemOffered` points at the License IRI, not the Product.
6. `potentialAction` is an IRI on `shop.openlinksw.com`, not a quoted string or an hfw-test URL.
7. Every prose literal (`name`/`description`/`comment`/`prefLabel`) carries `@en`.

## GATE: 0 FAIL

`python3 scripts/validate-offers-shacl.py output.ttl` — must pass before delivery.

## Loading into Shop

```sql
SPARQL define get:soft "no-sponge" LOAD <file:///path/to/output.ttl> INTO <urn:opl:shop:offering:sponging:cache:official> ;
```

## License

AGPL-3.0
