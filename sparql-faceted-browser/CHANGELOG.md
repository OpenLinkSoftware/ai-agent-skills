# Changelog

## 1.1.4 — 2026-12-30

- **New preset: OpenLink SemMedDB demo** (`semmed.demo.openlinksw.com/sparql`, Virtuoso), in the Featured group:
  relations extracted from biomedical literature. Starter types Disease or Syndrome, Pharmacologic Substance and Gene
  or Genome; searches Alzheimer, Aspirin, Insulin; entities Alzheimer's Disease, Aspirin, Insulin. Its
  CORS allowlist admits only `https://linkeddata.uriburner.com`, so the preset works in the URIBurner-hosted app, not in
  copies hosted elsewhere (see `references/endpoints.md`).

## 1.1.3 — 2026-11-30

- **New preset: OpenLink GeoSPARQL demo** (`geosparql.demo.openlinksw.com/sparql`, Virtuoso), in the Featured group.
  LinkedGeoData (OpenStreetMap) and GeoNames features with coordinates. Starter types City, GeoNames feature and
  Amenity; searches Benin City, Lagos, Brussels; entities Benin City (LinkedGeoData and GeoNames) and Lagos.
- **`gn:name` is a label property**, so GeoNames features show their names instead of a CURIE.
- **Map tab no longer goes blank** on a view whose state has no `pg` object (a set opened from a starter type sample):
  it read `nav.pg.map` without the `(nav.pg || {})` guard the other views use.

## 1.1.2 — 2026-11-10

- **Edges (properties) in the Advanced controls.** 1.1.1 put edge filtering only in the Settings panel behind the gear,
  as a bare list of names, and the Advanced tray itself offered node types but no edge types. The tray now has an **Edges**
  row beside the node kinds: one chip per link type found, with its icon, name and paths shown/total (for example
  "📍 death place 5/5"), `aria-pressed` on each, and **All** / **None**. Choosing a chip hides that link type, the paths that use it, and any
  resources left with no path, and the badge, status readout ("filters: hiding 2 edge types") and the Filter by list follow.
  The Settings panel's Edge filtering list (with All/None) edits the same set and now shows the same icons and live names.
  Two link types with the same name show their prefix (`city dbo`, `city dbp`).

## 1.1.1 — 2026-11-10

- **Find Connections now follows the KG Explorer contract** (rdf-infographic-skill: `SKILL.md` KG Explorer Basic and
  Advanced modes, `kg_explorer.js`, and the `kg-explorer-label-density` howto), which 1.1.0 only partly did.
  - **Edge labels are never hidden.** 1.1.0 hid every link name once a graph had more than 40 links, the mistake the
    label-density howto already corrected. They are now always drawn, in a pill, dimmed to 0.28 above 90 links and 0.82
    below, full on hover; the selected paths' labels are emphasised.
  - **Icons or Labels for links, Icons by default.** A compact icon per link (a pin for places, a ring for spouse, a
    graduation cap for advisor or education, a family, a building for employer, a pen for author, a trophy for awards, a
    factory for manufacturer or industry, a book for field or subject, a calendar, a puzzle piece for part-of, a tag for
    type, a link for anything else) with the name and the subject → object in the tooltip; switch to the text label
    in Controls or in Settings. The icon mapping is ours: the contract names only the Icons/Labels switch.
  - **Look.** Nodes are Class orange `#ea580c` or Instance green `#059669` (inputs keep a colour each), sized by how many
    links they have, white-ringed, with the name below the circle (15 characters, 24 for inputs) and a halo; links are the
    thin `#94A3B8` half-opacity line with a 14 px invisible hit line that thickens on hover; arrowheads point from
    subject to object only (grouping parallel links merges same-direction links only, never a double arrow); a
    backdrop-blur tooltip names the resource (kind, class, link count, description) or the predicate and its subject → object.
  - **Controls tray closed by default.** The graph shows a compact **Controls** button and a node/link badge. The tray holds
    Basic/Advanced, Classes/Instances chips with matching `aria-pressed`, a name filter, Icons/Labels, Group parallel links,
    Fit, Re-layout, PNG, Triples, a status readout and a colour legend.
  - **Advanced mode** adds node-type icons (person, organization, place, event, concept, resource, from each node's
    `rdf:type`) and kind chips, full screen, centre graph, and a Settings panel with a close button: charge and
    link-distance sliders and an Enable physics switch, predicate display, arrowheads (Directed or Hidden), the resolver
    used by "Open IRI" (none, URIBurner describe, or a custom pattern) and edge filtering with All/None. Preferences are kept in localStorage.
  - **Zoom isolation.** The graph no longer takes the mouse wheel until you click into it (accent border and a "Click
    outside to release zoom" hint); clicking anywhere else releases it.

## 1.1.0 — 2026-11-10

- **Find Connections: how are these resources connected?** It starts from a **⇄ Find Connections** button between Search
  and Explore, which opens the pane with a search box: type a name (suggestions ranked as in Entities) or paste an IRI or
  CURIE, then pick a resource to add it to the tray (2 to 5, kept across searches and in the link). A **⇄ Relate** button on
  each result and on a description adds to the same tray. The **Find Connections** tab searches for the chains of
  links, up to a chosen length (1 to 4, default 3), between every pair and draws them as one force-directed graph in the
  manner of RelFinder (semantechs.co.uk/relfinder): inputs coloured and larger, directed arrows, link names on the
  edges, parallel links as arcs (or grouped), node labels below the circles, drag to pin, double-click or **P** to release,
  zoom and pan, Fit and Re-layout.
  - **Path outlining.** Click a resource or a link to outline every path that uses it, or a path in the list to outline
    just that one with its links numbered in order; everything else dims. Esc or a click on the background clears it.
  - **Context menu on what you select.** Selecting a resource opens a menu at the pointer (right-click, Enter, the
    context-menu key or Space on a focused resource do the same); selecting a link opens one with its **Subject**,
    **Predicate** and **Object**. For each: **Describe** (opens the Description tab), **⇢ Start a trail here** (a resource)
    or **⇢ Browse things with this link** (a predicate), **⇄ Add as input**, and **↗ Open IRI**. The names in the path list
    open the same menu. Coming back to the tab keeps the layout, zoom and outline.
  - **Searching.** One plain SPARQL 1.1 query per pair, length and direction pattern (at most one change of direction by
    default: 2n patterns for length n, as in RelFinder; **Every direction pattern** tries all 2^n), so it runs on any
    endpoint and through the proxy. Shortest chains first, three queries at a time, results streaming into the graph,
    **Stop** at any time, capped at 300 paths / 150 resources. Generic links (rdf:type, owl:sameAs, wiki page links,
    categories) are left out unless **Include generic links** is on. The queries appear in the SPARQL tab.
  - **Filters and export.** Paths shown/total, filter by length and by link (with counts), All/None; Labels and
    Group parallel links toggles; **PNG** and **Triples** (Turtle of the links shown).
  - The D3 library (7.9.0, SRI-pinned) loads from cdnjs only when the tab is used.
- **Scripts:** `fct_state.py --relate IRI` (repeat for 2-5), `--rel-len N`, `--rel-all-shapes`, `--rel-generic`,
  `--view relations`; the link schema gains `nav.rel` (`references/state-schema.md`).
- **Fix: Wikidata labels in long lists.** The label lookup's JOLux branch made Wikidata answer HTTP 500 once the list
  of resources was long (a relationship search labels dozens at once), so names stayed as Q-numbers; the branch is left
  out on Wikidata, which has no JOLux data.

## 1.0.18 — 2026-11-03

- **Labels from `https://schema.org/name`.** The label lookup, the "in labels & names" search and the label probe now
  also read `https://schema.org/name` (URIBurner's sponged data uses it), not only `http://schema.org/name`; an entity
  named only there showed its CURIE (`velitchkov:me`) instead of its name. Full IRIs in the label property list are
  used as they are, never read as prefixed names.
- **Sponger proxy IRIs take their source's label.** A Virtuoso proxy IRI (`…/about/id/entity/https/w3id.org/do`) has
  no triples of its own; it is now labelled from the source IRI it encodes ("Decision ontology"), the IRI's own label
  still winning, and a label-less one shows the source's CURIE.
- Derived prefixes are no longer named after a URI scheme or `about` path segment (the proxy above showed as `https:do`).

## 1.0.17 — 2026-10-27

- **SPARQL tab panels collapse.** Each query is a collapsible section headed by its name and timing; only the first is
  expanded when the tab is opened, and opening another keeps it open until you leave the tab. Run, Copy and Endpoint ↗
  sit at the top of the open section.

## 1.0.16 — 2026-10-27

- **SPARQL tab: prefixed names and standard layout.** Each generated query is shown with its IRIs as CURIEs and a
  sorted `PREFIX` block (prefixes from the app's list; an entity or graph IRI that has none gets a short prefix named
  after its host, such as `sec:` or `bnf:`), `DEFINE` lines first, keywords upper-cased, function calls written
  `COUNT(?x)`, and one clause, block or triple pattern per line with two-space indentation (`WHERE {`, `} UNION {`,
  `;` continuation lines). Long `IN (…)` lists, `OPTION (…)` clauses and `&&` / `||` chains break one item per line.
  The text means exactly what the query sent means (the tokens are the same; a checker confirms that for sample
  queries), Run, Copy and Endpoint ↗ use the text shown, and edits are still kept per panel.
- **Presets dropped:** `https://datos.bcn.cl/sparql` (BCN, Chile) and `https://www1.siop.planejamento.gov.br/sparql/`
  (SIOP, Brazil), with their sample entries and rows in `references/endpoints.md`.

## 1.0.15 — 2026-10-27

- **Share copies the link in one click.** When the browser refused the clipboard write, Share showed the link in a box
  and left you to select and copy it. The copy now starts inside the click, with the link (shortened if asked) still
  being prepared, as a `ClipboardItem` holding a promise, so browsers that drop the click's permission while the
  shortening request runs (Safari, Firefox) no longer refuse it. Where that is unsupported, the plain clipboard write
  and then the old copy command are tried; only if all refuse does the page show the selected link with a **Copy**
  button. On touch devices the share sheet still opens, and the link is copied as well.

## 1.0.14 — 2026-10-27

- **Fuzzy search in the search-scope menu, only where the endpoint has it.** Three entries — **fuzzy: Jaro-Winkler**
  (typos in names, threshold 0.9), **fuzzy: Levenshtein** (edit distance, short codes such as tickers, threshold 0.6)
  and **fuzzy: N-gram cosine** (accents and partial words, threshold 0.4, 2-grams) — run
  `bif:contains … OPTION (FUZZY '…', FUZZY_THRESHOLD t, SIMILARITY ?s | DISTANCE ?d)` over the label properties, as in
  OpenLink's vec demo queries ("Chappelle Roan" finds Chappell Roan, "AAPLE" finds AAPL, "Kylian Mbappe" finds Kylian
  Mbappé). Members are ranked by the score, which shows beside each name (a similarity, or "1 edit" / "2 edits").
  An ASK on connect (`… OPTION (FUZZY 'jaro_winkler', FUZZY_THRESHOLD 0.9)`) decides whether the entries appear: a
  Virtuoso without the extension rejects the syntax (HTTP 400, SP030), which counts as off. A saved link with a fuzzy
  scope falls back to a label search on such an endpoint. Together with the vector probe, a link saved with either kind
  of scope is redrawn once its probe answers, with the result cache cleared first.
- **Scripts:** `fct_state.py --fuzzy jaro-winkler|levenshtein|ngram` sets the current set's text to a fuzzy match.

## 1.0.13 — 2026-10-26

- **About lists the source code.** A **Source code** row links the app's GitHub directory
  (OpenLinkSoftware/ai-agent-skills › sparql-faceted-browser), with the GitHub mark.
- **About shows the real version.** The Version row read "1.0 · built 2026-10-15" since the first release; it now
  matches the newest changelog heading. `APP_VERSION` and `APP_BUILT` sit next to a reminder to bump them with each release.
- **About credits reworded:** "Designed and debugged by OpenLink Software, with code generating assistance from
  Anthropic's Claude Code (Claude Opus 5.5)."

## 1.0.12 — 2026-10-26

- **Engine probe reports the Virtuoso version.** Connecting now asks `bif:sys_stat("st_dbms_name")` and
  `bif:sys_stat("st_dbms_ver")` instead of `bif:length`, so one query both identifies Virtuoso and gives its release,
  which the connection status shows (for example "Connected · virtuoso 08.03.3335"; the tooltip has the server name).
  If a locked-down Virtuoso refuses `sys_stat`, the old `bif:length` probe still identifies it, without a version.
  Vector-index support is still detected by its own ASK, since the version does not predict it.

## 1.0.11 — 2026-10-26

- **New preset: data.bnf.fr (Bibliothèque nationale de France)** under Libraries & humanities, at
  `https://data.bnf.fr/sparql`. It is a Virtuoso endpoint with CORS for any origin. The address
  `https://data.bnf.fr/sparql/` (with the slash) is the BnF query-editor page and returns 404 to queries, so the preset
  uses the version without it.

## 1.0.10 — 2026-10-26

- **Descriptions no longer list the same value twice.** On Virtuoso with the subproperty inference rule, a literal property
  could pass the annotation test in one branch of the description query and not in the other, so the same statement came
  back twice (SEC EDGAR financial observations showed `value`, `audited` and `unit` doubled). In de-duplicate mode the
  rows are now grouped on direction, property and value, with the count `SAMPLE()`d, so the page count and the
  statement total agree.

## 1.0.9 — 2026-10-22

- **Optional short links in Share.** Settings → **Share link shortener** (Off by default) makes Share copy a short link
  instead of the full one. Choices: URIBurner compressed URIs (`/c/create`, which the page can read only when it is
  served from linkeddata.uriburner.com), is.gd, v.gd, or a **Custom** https endpoint with `{url}` for the encoded link
  and an optional JSON field holding the short link (blank: the reply is the link). A short link is made by sending the
  full link to that service, so nothing is sent while the setting is Off. If shortening fails (service down, or no CORS
  for this page's origin) the full link is used and the toast says why. tinyurl.com answers only to its own origin, so
  it needs a relay behind the Custom option.

## 1.0.8 — 2026-10-22

- **Search by meaning (vector similarity), only where the endpoint has it.** On connect to a Virtuoso instance the app
  asks `ASK { ?s ?p ?o . ?o bif:knnSimilar "test" }`: `true` where a vector index is installed, `false` on a Virtuoso
  without one (a timeout leaves it unknown). Only then does the search scope offer **by meaning (vector similarity)**.
  Members are ranked by their best `bif:knnSimilar … OPTION (SCORE ?sc)` score, which shows beside each name; the trail
  chip reads "Meaning match", and facets, pivots and the SPARQL tab work as with any text match. Facet counts cover the
  nearest matches the index returns, not every literal. A link saved with this scope falls back to a label search on an
  endpoint without vector support. Never probed on Wikidata, generic SPARQL 1.1 or SPARQL-FED proxied endpoints.
- **New preset: OpenLink vector demo (DBpedia)** at `https://vec.demo.openlinksw.com/sparql`.
- **Scripts:** `fct_state.py --vector` makes the current set's text a meaning search (`"scope": "vector"` in the state).

## 1.0.7 — 2026-10-21

- **Description map is scoped to the entity.** When an entity has no coordinates of its own, the lookup now tries, in
  order: `owl:sameAs` twins on the same endpoint; the Wikidata twin's `wdt:P625` (DBpedia keeps none on many places,
  e.g. Paris); then one link further. The one-link step no longer follows `dbo:wikiPageWikiLink`, redirects,
  disambiguations, page links, `owl:sameAs` or primary-topic links, which used to plot up to 20 unrelated places that
  the article merely mentions and zoom the map out to fit them. The caption names the source ("Wikidata P625 via owl:sameAs").
- **No coordinates → the Location map is greyed out** with a note, instead of being left out without a word.

## 1.0.6 — 2026-10-18

- **Map tab, after the production RINF Atlas:**
  - **Grouped by area.** When more members are located than the limit, they are counted per grid cell in SPARQL
    (`GROUP BY` on the rounded coordinates) and drawn as numbered circles. All 62,352 RINF operational points open on one
    map; zooming in regroups at finer cells until the view holds no more than the limit, then draws each member.
  - **Layers.** Other classes can be added as layers from the dataset's classes (VoID or live counts) or by IRI. Each
    is located like the set, drawn under it in its own colour and grouped by area when large. The focused set's value
    filters apply to the layers by default (for example a country), as Atlas filters do.
  - **Lines between linked places.** A member with no line geometry of its own is drawn as a line when a sample of
    the set shows two links to located things on nearly every member, for example a section of line's `era:opStart`
    and `era:opEnd`; "Draw as" switches between lines and points.
  - Lines are placed by their first coordinate when the view is limited (areas still pass), so line sets fill in as
    the viewer zooms. New limit: 25,000 features.
- **Scripts:** `fct_state.py` adds `--map-layer`, `--map-layer-filters on|off`, `--map-shape` and `--map-limit 25000`.

## 1.0.5 — 2026-10-18

- **Default endpoint:** URIBurner (`linkeddata.uriburner.com/sparql`) replaces DBpedia.
  - The app opens on it unless a link names another endpoint, and lists it first in the Featured group.
  - `fct_state.py` and `fct_query.py` default to it when no `--ep` is given.
  - The DBpedia worked examples (README, `examples/`, `references/`) pass `--ep https://dbpedia.org/sparql`.
- **EU data portal preset:** new starter samples.
  - Types: Dataset, Catalog and Data Service.
  - Searches that return datasets: "air quality", "renewable energy", "Horizon 2020".
  - Entities: the CORDIS coronavirus dataset, and the Eurostat and Open Maps for Europe catalogues.
- **Unranked fallback:** when the ranked member query is refused without CORS headers, the app lists the members
  unranked instead of failing. data.europa.eu has no `IRI_RANK` and sends its error without those headers.

## 1.0.4 — 2026-10-17

- **Bundled app (`assets/`):**
  - New preset: ERA RINF (`graph.data.era.europa.eu/repositories/rinf-plus`, GraphDB), with operational points,
    sections of line and tunnels as starter types.
  - New presets on the same ERA GraphDB server: ERA vocabulary & requirements (`ERA-Onto`) and the ERA
    Organisation Code Register (`OCR-KG`), plus ERA-Lex, the EU railway legislation corpus (`era-lex`).
  - New preset: OpenLink demo server (`demo.openlinksw.com/sparql`), with Transfermarkt players, TCRD genes and NFL
    plays as starter types.
  - Labels: the batched label lookup uses `SELECT DISTINCT`. When a batch still reaches its LIMIT, the missing IRIs
    are asked again instead of being cached as unlabelled. Before this, labels copied across many graphs (the demo
    server's `rdf:type`) left entity headings showing raw IRIs.
  - Thumbnails also accept image URLs stored as plain literals.
  - DBpedia is the pinned default: opening the app without a view link always starts on DBpedia, not on the last
    endpoint used. Links still open on their own endpoint, and other Settings are still remembered.
  - Descriptions show a **Location** map (Leaflet with OpenStreetMap tiles, loaded only when needed) when the entity
    has `geo:lat`/`geo:long`, GeoSPARQL `asWKT` (directly or through `hasGeometry`; points, lines and polygons),
    Wikidata P625, `georss:point` or `schema:geo`. This follows fct-dev's map for `geosparql:asWKT`.
    The map zooms with the mouse wheel, and opens outside the app: full screen, as a standalone map page in a new
    tab, as a GeoJSON download, or in OpenStreetMap.
  - **Map tab** for the focused set, in the manner of RINF Atlas. It draws the members that have a location (points
    and lines, on a canvas), coloured by their type in the dataset's own vocabulary, with a legend. It follows the
    trail, so facets narrow it, and changing a facet keeps the map open. Members without their own geometry are
    located one link away (RINF operational points through `era:netReference`). The map shows up to 1,000, 3,000 or
    10,000 features, and offers full screen and a GeoJSON download. Descriptions use the same one-link fallback.
  - `fct_state.py --view map` builds a link that opens the Map tab.
  - **Multi-select facets (OR):** the ∨ button in a value list adds an alternative, giving for example
    "any of In country France or Germany or Italy". A property's value list ignores its own value filter, so the
    other values stay listed (selected ones are ticked) and the list stays open while you add more. Condition JSON:
    `vs: [TERM, …]`. Skill: `fct_state.py --pv-or P=V`, and `fct_query.py` uses the same semantics.
  - **Map: Colour by** a property of the set with 2–15 distinct values (for example RINF's type of operational point)
    instead of type, with a legend.
  - **Map: Limit to map view** re-queries as you pan and zoom. It reuses what the first load found (the link and the
    lat/long or WKT branch), and boxes points numerically: 2 s instead of over 45 s on RINF. Map options travel in the
    link (`pg.map`; skill: `--map-by`, `--map-limit`, `--map-in-view`).
  - New presets: Fedlex (Swiss federal law) and Legilux (Luxembourg legislation), both at `/sparqlendpoint`.
  - JOLux labelling: `jolux:title` is a label property. Works and acts take their title from
    `jolux:isRealizedBy/jolux:title`, in the preferred language when `jolux:language` names it.
  - Text search falls back to `CONTAINS` on a Virtuoso without a free-text index (checked at connect).
  - Endpoints whose gateway rejects FOAF IRIs (checked at connect) get queries without FOAF terms.
  - Header: the app's mark is now the OpenLink logo used on openlinksw.com (the minimal blue mark), embedded at 2x.
  - Footer redesign: a main tier (logo behind a hairline divider, the tagline with an accent rule, chips linking the
    sparql-faceted-browser skill and the OpenLink AI Agent Skills collection on GitHub, and a one-line note), above a
    base bar for the rights notice and copyright. On phones it stacks.
  - SPARQL tab: each query is editable and has a **Run** button (or ⌘/Ctrl+Enter) that shows results in place
    (table, ASK true/false, or the error). The endpoint's own result page is still one click away.
  - Presets: Datao (`sparql.datao.net`) removed after failing the `ASK { ?s ?p ?o }` probe (HTTP 503, re-checked on
    2026-10-17). The Italian Chamber of Deputies (`dati.camera.it`) stays: an earlier run of this release removed it
    after HTTP 502s, but it answers again (HTTP 200 on two probes).
  - The location map also reads WGS84 `geo:geometry` and direct schema.org `latitude`/`longitude`, uses plain
    triples rather than property paths (so the query survives the URIBurner proxy), and dims tiles in dark mode.
    This folds in a parallel 1.0.4 map from another working session.
- **Scripts:** `fct_state.py` adds `--pv-or`, `--view map`, `--map-by`, `--map-limit` and `--map-in-view`, plus the
  `era:` and `jolux:` prefixes. `fct_query.py` understands OR conditions (`vs`), and a property's value list ignores
  that property's own filter, as in the app.

## 1.0.3 — 2026-10-16

- **Bundled app (`assets/`):**
  - Settings gains a **Virtuoso reasoning & sponging** section, replacing the free-text rule field and the sameAs
    checkbox (old values migrate):
    - inference rule set (`DEFINE input:inference`), checked on the endpoint with one ASK per candidate; the default
      is `urn:rdfs:subclass:subproperty:inference:rules` on URIBurner and none elsewhere;
    - fct-dev's "Same As" (`input:same-as`) and IFP (`input:ifp`) modes;
    - Sponger modes (`get:soft`, `input:grab-*`), applied to entity descriptions by default.
  - A pragma the endpoint refuses is dropped for that endpoint and the query re-runs. For example, DBpedia refuses the
    Sponger with SR186.
  - `schema:jobTitle` literals are folded with `SAMPLE()` like the other annotation properties.
  - Also: a Stop control for running queries, an image viewer for thumbnails, and a top bar that never reflows.
  - DBpedia's starter samples lead with Benin City.
- **Examples:** the Describe and Language examples use `dbr:Benin_City` instead of `dbr:Lagos`, with output re-run
  from `fct_query.py`.

## 1.0.2 — 2026-10-15

- **New presets:** 11, each with start samples (types, entities, search words) checked with the app's own query
  shapes. They are listed in `references/endpoints.md`.
  - **Direct, with CORS:** Italian Chamber of Deputies, dati.gov.it, datos.gob.es, LIBRIS, Data for Humanities
    (ABES), WikiPathways, OMA, OrthoDB and 3LGM². Aragon Open Data's samples are refreshed.
  - **Through the URIBurner proxy only:** datos.bcn.cl and SIOP (Brazil). Neither sends CORS headers on https.
  - **Left out:** datos.infolobby.cl. Its certificate names `*.cplt.cl`, plain http is blocked on an https page, and
    it refuses the proxy with 403.
- **Removed preset:** Protein Ontology (`sparql.proconsortium.org`).
- **Bundled app (`assets/`):**
  - adds the new presets;
  - proxied endpoints skip the engine check, which URIBurner refuses inside `SERVICE` after 45–90 s, and use the
    generic SPARQL 1.1 profile.

## 1.0.1 — 2026-10-15

- **Describe language filter:** it no longer depends on `SAMPLE()` de-duplication.
  - Modes are now `sample` (Virtuoso default), `lang` (any other engine) and `all` (`--all-langs`).
  - The bug: on a non-Virtuoso endpoint such as QLever, `dbo:abstract` showed in 11 languages despite the English
    default.
- **Annotation properties:** `dbo:abstract` now counts as one.
- **Bundled app (`assets/`):**
  - the language filter applies on every engine, and "All values & languages" is always offered;
  - the facet column is sticky and scrolls inside itself, as in fct-dev;
  - the results pane scrolls into view when a query starts while it is off-screen;
  - the connect status names each handshake step.

## 1.0.0 — 2026-10-15

First release.

### Scripts
- `scripts/fct_state.py` builds, edits and decodes SPARQL Faceted Browser links (`#s=` view state, `&cfg=` link
  language).
  - **App instance:** `--app`, then `FCT_APP_URL`, then the URIBurner default. `check-app` verifies a named instance.
- `scripts/fct_query.py` runs the app's own query shapes for a view and prints the rows with the matching link.
  - **Queries:** members, count, type and property facets, values, Distinct (Count), overview and describe.
  - **Engines:** Virtuoso (bif:contains, IRI_RANK, Anytime, annotation `SAMPLE()` folding), generic SPARQL 1.1, and
    Wikidata (EntitySearch, wdt:P31).
  - **Fallbacks:** SR185, SR353, cost-estimate refusals, gateway errors, and SPARQL XML replies.
  - **Labels:** chosen the same way as the app (exact language, then prefix, then untagged); shown as label, then
    CURIE, then raw IRI.

### Documentation
- `SKILL.md` covers the interaction modes (answer, list + link, summon the app, refine, facets, pivot, describe,
  read back, language, another instance) and the rules for links and IRIs.
- `examples/interaction-modalities.md` has one worked example per mode, from live DBpedia runs.
- `references/` describes the link format, query templates, preset endpoints and request-to-trail mappings.

### App
- `assets/sparql-faceted-browser.html` is the app (1.0, built 2026-10-15) for self-hosting.
  - **New in this build:** `&cfg=` language links.

### Verified
- **App parity**, checked in a real browser: the same 10 members in the same order with the same labels (DBpedia,
  "Einstein" + dbo:Person, German), and the same 8 values with the same counts (actors in Nolan's films).
- **Links:** links made by the app decode and answer correctly.
- **Language:** `&cfg=` sets the app's language ("de (from this link)").
- **Instances:** `check-app` accepts the URIBurner instance and rejects a non-app URL.
