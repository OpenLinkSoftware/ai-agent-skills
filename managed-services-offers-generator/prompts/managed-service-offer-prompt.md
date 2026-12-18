# Managed Service Offer Prompt Template

Fill every `{placeholder}`. One Offer/License/PriceSpecification triple per
tier/region combination requested — repeat the whole block per tier if more
than one is being generated in the same file, all sharing the single Product
block and (ideally) a single `source:` document block.

```turtle
@prefix schema: <http://schema.org/> .
@prefix skos: <http://www.w3.org/2004/02/skos/core#> .
@prefix powder-s: <http://www.w3.org/2007/05/powder-s#> .
@prefix oplofr: <http://www.openlinksw.com/ontology/offers#> .
@prefix opllic: <http://www.openlinksw.com/ontology/licenses#> .
@prefix oplsof: <http://www.openlinksw.com/ontology/software#> .
@prefix oplshop: <http://www.openlinksw.com/ontology/shop#> .
@prefix gr: <http://purl.org/goodrelations/v1#> .
@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .
@prefix source: <http://virtuoso.openlinksw.com/data/turtle/{output-filename}> .

source: a schema:CreativeWork ;
  schema:name "{Document title}" ;
  schema:description "{What this document's offers cover}" ;
  schema:author <http://www.openlinksw.com/#this> ;
  schema:datePublished "{iso-datetime}"^^xsd:dateTime ;
  schema:dateModified "{iso-datetime}"^^xsd:dateTime .

<http://data.openlinksw.com/oplweb/VirtuosoManagedService#this> a schema:Service ;
  schema:name "Virtuoso Managed Service"@en ;
  schema:applicationCategory "Hosted Database Service"@en ;
  schema:applicationSubCategory "Fully-managed Virtuoso Universal Server, hosted on AWS"@en ;
  schema:description """A fully-managed Virtuoso Universal Server instance (single-server) or RDF Cluster, provisioned automatically in AWS on purchase via the Phase 7 commissioning adapter. The buyer receives Conductor and SPARQL endpoint URLs plus a portal claim link once provisioning completes."""@en ;
  schema:provider [ a schema:Organization ; schema:name "OpenLink Software"@en ; schema:url <https://www.openlinksw.com/> ] ;
  schema:url <https://www.openlinksw.com/vspdocs/> .

<http://data.openlinksw.com/oplweb/offer/Offer-ManagedService-{Tier}-{Region}#this>
  a schema:Offer, oplofr:SubscriptionOffer ;
  skos:prefLabel "Virtuoso Managed Service - {Tier name} ({Region})"@en ;
  schema:name "Virtuoso Managed Service - {Tier name} ({Region})"@en ;
  schema:description "{One sentence: what tier, hosted where, billed how}"@en ;
  schema:comment "Purchasing this offer commissions a running Virtuoso instance via the AWS Managed Service commissioning adapter (Phase 7). No manual provisioning required -- the buyer receives Conductor/SPARQL endpoint URLs and a portal claim link after purchase."@en ;
  powder-s:describedby source: ;
  schema:potentialAction <https://shop.openlinksw.com/shop/cart.vsp?command=add&item={percent-encoded Offer IRI}> ;
  schema:validFrom "{iso-datetime}"^^xsd:dateTime ;
  schema:validThrough "{iso-datetime, +3 months}"^^xsd:dateTime ;
  schema:priceSpecification <http://data.openlinksw.com/oplweb/offer-unitprice/ManagedService{Tier}{Region}PriceSpecification#this> ;
  schema:itemOffered <http://data.openlinksw.com/oplweb/license/ManagedServiceLicense-{Tier}-{Region}#this> ;
  oplofr:isMemberOf <http://data.openlinksw.com/oplweb/OfferGroupManagedService#this> ;
  oplofr:offerNumber "KG-MANAGED-SERVICE-{TIER}-{REGION}" ;
  schema:businessFunction gr:Sell ;
  skos:related [ <http://www.openlinksw.com/ontology/products#hasFamily> <http://data.openlinksw.com/oplweb/product_family/virtuoso#this> ] .

<http://data.openlinksw.com/oplweb/offer-unitprice/ManagedService{Tier}{Region}PriceSpecification#this>
  a schema:UnitPriceSpecification, oplofr:RetailUnitPriceSpecification ;
  schema:name "Virtuoso Managed Service - {Tier name} ({Region})"@en ;
  powder-s:describedby source: ;
  schema:priceCurrency "USD"^^xsd:string ;
  schema:validFrom "{iso-datetime}"^^xsd:dateTime ;
  schema:validThrough "{iso-datetime, +3 months}"^^xsd:dateTime ;
  schema:price "{price}"^^xsd:decimal ;
  oplofr:intervalCount 1 ;
  oplofr:interval "{month|year}" ;
  schema:unitCode "C62" .

<http://data.openlinksw.com/oplweb/license/ManagedServiceLicense-{Tier}-{Region}#this>
  a schema:Product, opllic:ProductLicense, opllic:SubscriptionLicense, opllic:ManagedServiceLicense ;
  skos:prefLabel "Virtuoso Managed Service License - {Tier name} ({Region})"@en ;
  schema:name "License for Virtuoso Managed Service - {Tier name} ({Region})"@en ;
  schema:description "{What this license grants, and for how long the subscription stays active}"@en ;
  powder-s:describedby source: ;
  oplsof:hasDatabaseFamily oplsof:Virtuoso ;
  oplsof:hasOperatingSystemFamily oplsof:OSFamilyAny ;
  opllic:productLicenseOf <http://data.openlinksw.com/oplweb/VirtuosoManagedService#this> ;
  opllic:hasDuration <http://data.openlinksw.com/oplweb/license/License-Duration#{ongoing-subscription|annual}> ;
  opllic:partOf <http://data.openlinksw.com/oplweb/offer/Offer-ManagedService-{Tier}-{Region}#this> ;
  oplshop:managedServicePlanTier "{Tier}"^^xsd:string ;
  oplshop:awsRegion "{Region}"^^xsd:string ;
  schema:image <https://virtuoso.openlinksw.com/images/OPL-VIRTOFFER-5CON-16CORE.png> .
```

Notes:
- `{Tier}` must be a real `commission_handler.py` tier string (see `../references/managed-service-plan-tiers.md`), not an invented display name.
- `opllic:hasDuration`: `#ongoing-subscription` for `oplofr:interval "month"`, `#annual` for `oplofr:interval "year"` — never mix these up (see `shacl/managed-service-offer-shape.ttl`'s `ManagedServiceDurationConsistencyShape`).
- One `source:` block, reused by every tier/region's triples, if generating several tiers into one file.
