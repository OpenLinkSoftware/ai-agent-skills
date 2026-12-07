---
name: data-twingler
description: Execute SQL, SPARQL, SPASQL, SPARQL-FED, and GraphQL queries against live data spaces and knowledge graphs via OpenLink's OpenAPI-compliant web services. Use this skill whenever the user wants to query a database, RDF store, or SPARQL endpoint; explore a knowledge graph or data space; asks "How to ...", "Define the term ...", or poses a question against a known article or graph context; or mentions linkeddata.uriburner.com, Virtuoso, OPAL, or OpenLink services. Full query templates are in references/query-templates.md — load that file before constructing any predefined query. Optional System One (Jev) judgment modality for template/endpoint/protocol routing is in references/jev-judgment-modality.md (default jev-shadow; fail-open).
license: See LICENSE.txt
---

# OpenLink Data Twingler (v2.0.96)

Enhances LLM responses with RAG by routing user intent to the right query
language and live endpoint. Covers SQL, SPARQL, SPASQL, SPARQL-FED, and
GraphQL — all driven by natural language, no imperative programming required.

---

## Defaults & Settings

| Parameter | Value |
|---|---|
| SPARQL Default Endpoint | `https://linkeddata.uriburner.com/sparql` |
| SPARQL Result Format | `text/x-html+tr` |
| SPARQL / SQL Timeout | 30 seconds |
| SPARQL Max Results | 20 (unless overridden) |
| Graph IRI Discovery LIMIT | 50 |
| GraphQL Default Endpoint | `https://linkeddata.uriburner.com/graphql` |
| GraphQL Query Depth Limit | 10 |
| SQL Default | `SELECT TOP 20 * FROM Demo.Demo.Customers` |
| Cache TTL | 3600 seconds |
| Parallel Execution | Enabled |
| Tabulate All Results | Yes (all query types) |
| Semantic Variant Retries | 3 |
| Fallback Endpoints | `https://kingsley.idehen.net/sparql`, `https://demo.openlinksw.com/sparql` |
| Local RDF Directories | Fallback only: `~/Documents/LLMs/*/rdf/`, `~/Documents/LLMs/GPT5-Chat-Generated/rdf/`, `./rdf/` |
| Auto-Discover Local RDF | Enabled for fallback only — scans model-root RDF directories and `./rdf/` after endpoint exhaustion |
| Vector Similarity Threshold (Local) | 0.75 (only when a real embedding model is available; see Local RDF Similarity Matching) |
| Vector Candidate Types | `schema:Question`, `schema:DefinedTerm`, `schema:HowTo`, `schema:HowToStep`, `skos:Concept` |
| Vector Capability Probe | **Required** before any vector step on an endpoint; result cached per endpoint for the session (see Vector Capability Probe Gate) |
| Vector Search Endpoint | `https://vec.demo.openlinksw.com/sparql` — supports `bif:knnSimilar`; offered when the target endpoint fails the probe |
| Known Vector Support (2026-12-07) | `vec.demo.openlinksw.com`: `bif:knnSimilar`. `demo.openlinksw.com`: no `bif:knnSimilar`; legacy cosine needs an authenticated account (SR186). `linkeddata.uriburner.com`: none. Always re-probe; this row is a hint, not a substitute |
| Server-Side Vector Similarity Threshold | 0.5 (legacy `vvec_cosine_similarity_openai` path only) |
| Vector Discovery Candidates | 20 entities per search |
| Vector Literal Pool | 500 nearest literals (`LIMIT` inside `bif:knnSimilar`'s `OPTION`; the server default is 100) |
| Rank Fusion | Vector-corroborated Reciprocal Rank Fusion, constant `k = 60` (see step 1c) |
| Vector Fusion Window | Vector ranks 1–10 with score ≥ 0.85 (provisional; see step 1c) enter the ranked list and can corroborate keyword hits |
| Vector Expansion Hops | 1 (top 5 seeds from the corroborated ranked list; never an uncorroborated keyword hit) |
| `judgmentModality` | `jev-shadow` (`none` \| `jev-shadow` \| `jev-active`) — published default; operators may override per session |
| Jev fail-open | Missing key, timeout, API error, `enabled:false`, or "bypass jev" / "no jev" → non-Jev path |

---


## Judgment Modality (optional System One)

Optional **Jev / Laya / NanoJev** judgment over Data Twingler’s **template + routing**
catalog — same contract as agent-rdf-memory step 306, different candidates.

| Role | Owner |
|---|---|
| Checkable query procedures (SQL / SPARQL / SPASQL / FED / GraphQL templates, protocol ladder) | **This skill** |
| Decision-grade routing (which family/template/endpoint/rung; stop vs retry) | **System One** when modality ≠ `none` |
| Authoring new templates, explaining results, open-ended repair | **LLM (System Two)** |

**Published default: `jev-shadow`.** Log System One Choice/Noul/Score beside the
current router decision without overriding. Set `jev-active` for a session or
deployment when you want System One to honor thresholds (still **fail open** to
Execution Routing). Use `none` to disable.

Load `references/jev-judgment-modality.md` before applying shadow or active
judgment. Honor explicit user protocol/endpoint preferences **before** any Jev
Choice. Jev never invents query strings.

Sister harness: `agent-rdf-memory/howto/jev-judgment-modality.ttl`.

---
## Query Language Routing

## Execution Routing

Default execution order for query execution:
1. Direct native endpoint calls with `curl` or the query protocol's simplest direct mechanism
2. URIBurner REST functions such as `sparqlRemoteQuery`, `sparqlQuery`, `graphqlEndpointQuery`, `graphqlQuery`, `execute_spasql_query`, and `execute_sql_query`
3. Terminal-owned OAuth flow — when the endpoint requires OAuth 2.0 authentication, execute the OAuth 2.0 flow from the terminal (authorization code, client credentials, or device flow), capture the Bearer token, and inject it into subsequent REST/OpenAPI calls via `Authorization: Bearer {token}` headers
4. MCP via `https://linkeddata.uriburner.com/chat/mcp/messages` or `https://linkeddata.uriburner.com/chat/mcp/sse`
5. Authenticated LLM-mediated execution via `https://linkeddata.uriburner.com/chat/functions/chatPromptComplete`
6. OPAL Agent routing using recognizable OPAL function names

If the user's prompt expresses a protocol preference such as `curl`, `REST`, `OpenAI`, `MCP`, `SSE`, `streamable HTTP`, or `OPAL`, follow that preference instead of the default order.

Read `references/protocol-routing.md` when you need exact routing guidance.
Read `references/sparql-syntax-rules.md` before constructing any SPARQL query.

### SQL
Default: `SELECT TOP 20 * FROM Demo.Demo.Customers`
Apply `TOP 20` unless a row limit is specified. Tabulate results.

### SPARQL
Use default endpoint. Format `text/x-html+tr`. Max 20 rows. Tabulate results.

### SPARQL-FED
**Trigger:** User explicitly names a SPARQL endpoint URL in the prompt.
- Named endpoint → `SERVICE` block (remote); default endpoint → outer processor.
- `SERVICE` block **must** contain a `SELECT` with an inner `LIMIT`.

### Remote SPARQL Endpoint Intent
**Trigger:** User names a known remote knowledge graph or endpoint brand, even
when the prompt does not include the endpoint URL literally. Examples:
`DBpedia`, `Wikidata`, `Bio2RDF`, `UniProt`, or "Using DBpedia...".

For API, REST, MCP, OPAL, or A2A-mediated execution, normalize the intent to a
remote SPARQL call before invoking a backend function:

| Mention | Endpoint URL |
|---|---|
| `DBpedia` | `https://dbpedia.org/sparql` |
| `Wikidata` | `https://query.wikidata.org/sparql` |

Required parameter contract:
- Remote SPARQL function: provide both `url` and `query`.
- Local SPARQL function: provide `query` and `format`.
- SPASQL function: provide `sql`; include `max_rows`, `timeout`, and `format`
  when the function surface supports them.

Never call an OPAL/A2A backend query function with only the natural-language
prompt when the target function requires structured parameters. If the user
names a remote KG such as DBpedia, first generate the concrete SPARQL query and
bind the endpoint URL, then invoke the function.

### SPASQL
Wraps SPARQL inside SQL: `FROM (SPARQL ... WHERE ...) AS <alias>`

**Interactive execution (browser):** When generating HTML infographics or other user-facing documents with live SPASQL query links, use the SPASQL Query Builder (`/spasqlqb/`) endpoint with permalink encoding — not the SPARQL endpoint.

| Item | Value |
|---|---|
| Base URL | `https://linkeddata.uriburner.com/spasqlqb/` |
| Permalink parameter | `permlink_e` |
| Permlink JSON structure | `{ "v": 1, "url": "/XMLA", "dsn": "DSN=Local_Instance", "uid": "", "pwd": "", "path": null, "tab": "exec", "idx": null, "fkey": null, "ref": null, "exec": { "sql": "<SPASQL query>" } }` |
| DSN for URIBurner | `DSN=Local_Instance` |
| DSN for demo.openlinksw.com | `DSN=Local_Instance` |
| Encoding | URL-encode the entire JSON object as the `permlink_e` query parameter value |
| SPASQL query format | The `sql` value must be the full `SELECT ... FROM (SPARQL ...) AS ...` statement |

Example permalink URL:
```
https://linkeddata.uriburner.com/spasqlqb/?permlink_e=%7B%22v%22%3A1%2C%22url%22%3A%22%2FXMLA%22%2C%22dsn%22%3A%22DSN%3DLocal_Instance%22%2C%22uid%22%3A%22%22%2C%22pwd%22%3A%22%22%2C%22path%22%3Anull%2C%22tab%22%3A%22exec%22%2C%22idx%22%3Anull%2C%22fkey%22%3Anull%2C%22ref%22%3Anull%2C%22exec%22%3A%7B%22sql%22%3A%22SELECT%20movie%5CnFROM%20%28SPARQL%5Cn%20%20PREFIX%20dbr%3A%20%3Chttp%3A%2F%2Fdbpedia.org%2Fresource%2F%3E%5Cn%20%20PREFIX%20dbo%3A%20%3Chttp%3A%2F%2Fdbpedia.org%2Fontology%2F%3E%5Cn%20%20SELECT%20%3Fmovie%20WHERE%20%7B%5Cn%20%20%20%20SERVICE%20%3Chttp%3A%2F%2Fdbpedia.org%2Fsparql%3E%20%7B%5Cn%20%20%20%20%20%20%3Fmovie%20rdf%3Atype%20dbo%3AFilm%20%3B%20dbo%3Adirector%20dbr%3ASpike_Lee%20.%5Cn%20%20%20%20%7D%5Cn%20%20%7D%5Cn%29%20AS%20movies%22%7D%7D
```

**Programmatic execution (REST):** For API/agent consumption, use `Demo.demo.execute_spasql_query` via URIBurner REST functions at `https://linkeddata.uriburner.com/chat/functions/execute_spasql_query` with parameters `sql` (required — the SPASQL query string prefixed with `SPARQL`), `max_rows`, `timeout`, `format` (`json`, `jsonl`, or `markdown`).

### GraphQL
Endpoint: `https://linkeddata.uriburner.com/graphql`. Depth: 10. Introspection on.

---

## Prompt Analysis (First Stage)

Before any template is matched or any query runs, analyze the prompt. The
Semantic Variant Fallback reuses this same decomposition when discovery returns
nothing; run it once up front and keep the result.

1. **Decompose** the prompt into subject, predicate and object. Example: "How
   does OWL_DSL work?" gives subject `OWL_DSL`, predicate "work", no object.
2. **Name the intent** ("asking how to Z", "seeking a definition of Y", "looking
   for a question about X", "asking what X is") and the entity types that would
   satisfy it (`schema:HowTo`, `schema:DefinedTerm`, `schema:Question`,
   `skos:Concept`).
3. **Derive the key terms** for keyword discovery (the subject's key nouns
   joined with `AND`) and hold up to 3 equivalent phrasings in reserve for the
   Semantic Variant Fallback (`Semantic Variant Retries` in Defaults).
4. **Pick the template** the intent maps to, using the table below.
5. **Read designations.** Note anything the prompt says about how the query
   should run: a request for reasoning or inference, a named inference rule set,
   `sameAs` or IFP handling, a macro library IRI, an endpoint or a graph. These
   feed *Reasoning and Inference Pragmas* below. Never infer a designation the
   prompt did not make.

Report the decomposition, intent, key terms, template and designations in a
short line before discovery runs.

---

## Predefined Prompt Templates

⛔ **PRE-BUILD CHECK**: Before producing output, re-read the relevant workflow section above and re-read any checklists or verification gates defined in this skill. Confirm each checklist item before writing output. Build to pass — do not retro-fit. Apply the CLAUDE.md Anti-Drift Protocol: re-read spec section before build, gate-first validation, section-by-section delivery.

**Always** load `references/query-templates.md` and match the user's intent to
a template **before any query execution** — this gate applies to direct
SPARQL/SPASQL/SQL, ad-hoc queries, and general LLM knowledge alike. No query
of any kind may execute until template matching is attempted first.

**A template "matches"** when the user's intent maps to a trigger phrase after
honest assessment. "No match" means no trigger phrase in the table below
applies — not that results are expected to be empty or that a direct query
seems faster.

| # | Trigger | Template in references/ |
|---|---|---|
| 1 | "Explore this Data Space" | T1 — Entire data space |
| 2 | "Explore knowledge graph {G}" | T2 — Specific KG |
| 3 | "Explore {G} with reasoning & inference" | T3 — KG + inference |
| 4 | "Using endpoint {E}, explore graph {G}" | T4 — SPARQL-FED |
| 5 | "How to {X}" | T5 — HowTo (2-step) |
| 6 | "{Question}" with article/graph context | T6 — Q&A UNION (2-step) |
| 7 | "Define the term {X}" | T7 — DefinedTerm (2-step) |
| 8 | "What is {X}?" / "Can you explain what {X} is?" / "Tell me about {X}" | T8 — Direct Entity Description (1-step) |
| 9 | "Vector search for {X}" / "Semantic search for {X}" / "Hybrid search for {X}" | T9 — Vector / hybrid search |
| 10 | "List vector indexes" / "Find available vector indexes" / "Which vector indexes can I search?" | T10 — Vector index discovery |

### Reasoning and Inference Pragmas

Ontology enters in two places. LOAM holds howtos, traces and rules as RDF in
terms from the relevant ontologies. This skill controls SPARQL reasoning and
inference with pragmas in the query it sends. Reasoning is scoped to the query:
never materialize entailments into a graph.

| Reasoning | Pragma | Needs |
|---|---|---|
| `owl:sameAs` | `DEFINE input:same-as "yes"`; modes `"SAME_AS_S"`, `"SAME_AS_O"`, `"SAME_AS_S_O"` (subjects and objects), `"SAME_AS"`, `"SAME_AS_P"` | no rule set |
| Subsumption (`rdfs:subClassOf`, `rdfs:subPropertyOf`) | `DEFINE input:inference "<rule set>"`, for example `"urn:rdfs:subclass:subproperty:inference:rules"` (T3) | a rule set registered on the endpoint |
| Inverse functional properties | `DEFINE input:ifp "IFP"` (or `"IFP_S"`, `"IFP_O"`); the IFPs come from a rule set such as `"virtrdf-ifp"` | a rule set registered on the endpoint |
| Custom inference rules (SHACL `sh:SPARQLRule` compiled with `SHACL_RULES_COMPILE_GRAPH`, or SPIN) | `DEFINE input:macro-lib <library IRI>` | a library registered on the endpoint |

Checked on 2026-12-05: each pragma above compiled on
`linkeddata.uriburner.com` (an `ASK` probe). Compiling shows the endpoint accepts
the pragma, not that results change; compare with the pragma commented out.

**How a pragma reaches a query.** It is designated in one of three places:

1. **The prompt** asks for reasoning or names the rule set or library ("with
   reasoning and inference", "using the macro library `<IRI>`").
2. **A template** carries it: T3 carries `input:inference`, and a template for a
   domain can carry `input:macro-lib`.
3. **A howto or standing preference** in LOAM mandates it.

If two designations name different rule sets or libraries, report both and ask
which to use. Do not choose silently.

**Using a pragma.**

- Pragma lines come first, above any `PREFIX` lines. For SPASQL, keep the leading
  `SPARQL` keyword.
- Probe on the endpoint the query will hit before relying on a name:
  `DEFINE input:inference "<rule set>" ASK { ?s ?p ?o }` or
  `DEFINE input:macro-lib <library IRI> ASK { ?s ?p ?o }`. An unregistered name
  fails with `SP031` (`undefined inference rule set`, or `Unknown SPARQL macro
  library`).
- Registration is per endpoint. Observed 2026-12-05: the
  `semantic-web-reasoning-3-imdb-rules.ttl#library` macro library is registered on
  `vec.demo.openlinksw.com`, and not on `linkeddata.uriburner.com` or
  `demo.openlinksw.com`. When a designated library is missing on the default
  endpoint, route to one that has it only if the prompt names that endpoint or
  the user confirms; otherwise report the gap.
- Rules compiled from SHACL attach through the shape's target class, so the query
  must state that class (for example `?movie a schema:Movie`).
- **No pragma by default.** T5–T8 as written carry none. Run them plain unless a
  designation above applies.
- Report which pragma ran, and show an identical query with the pragma lines
  commented out (`# DEFINE ...`) so its effect is visible. If an endpoint
  refuses a pragma, report it.

### Vector Capability Probe Gate (before any vector step)

Vector support differs per Virtuoso instance and cannot be assumed. Before the
first vector step against an endpoint — T9, Graph IRI Discovery step 1b, or a
vector semantic-variant retry — run **VP — Vector Capability Probe** in
`references/query-templates.md` against that endpoint and cache the result for
the session:

| Probe outcome | Capability record | Consequence |
|---|---|---|
| `bif:knnSimilar` probe returns rows | `knn_similar = yes` | T9 (RDF literals) and step 1b-A run here |
| Probe returns no rows and no error | `knn_similar = unknown` | Report it; no T9 / 1b-A here |
| Probe fails with `SP031` (free-text options on a plain pattern) | `knn_similar = no` | No T9 / 1b-A here |
| `vvec:hasEmbedding` ASK true and one-row cosine call succeeds | `vvec_cosine = yes` | Step 1b-B (legacy) may run |
| Cosine call fails with `SR186` (no permission) | `vvec_cosine = auth-required` | Offer to authenticate (OAuth, see protocol-routing.md); otherwise skip 1b-B |
| Network/TLS failure | `unknown` | Report it; do not record `no` |

Rules:

- Never infer vector support from the endpoint's name, from this skill's
  Known Vector Support row, or from T10. **An empty `urn:vvec:indexes` result is
  not evidence of missing vector support**: that graph is a view over a table
  with no grants for non-DBA readers, and it returns nothing anonymously even
  on `vec.demo.openlinksw.com`, where vector search works.
- When the user asks for vector search on an endpoint whose probe fails, say so
  and offer the configured `Vector Search Endpoint`. Do not switch silently,
  and do not fall back to keyword search while calling it vector search.
- Report the capability record (endpoint + outcome) alongside vector results.

### Vector / Hybrid Search Routing (T9, T10)

**Explicit requests.** For "vector search", "semantic search", or "hybrid
search" requests, run the probe gate, then load T9 in
`references/query-templates.md` and choose the surface by where the text is stored:

| The text is in | Use |
|---|---|
| RDF literals, in any graph (default) | `bif:knnSimilar` |
| Resources enrolled in a SPARQL vector index | `bif:vector_search` |
| A text column of a SQL table | `X_SIMILAR` / `VECTOR_DISTANCE` |

With `bif:knnSimilar`, always bind the score (`OPTION (SCORE ?sc)`), and raise
`LIMIT` inside `OPTION` when a type or filter leaves too few rows: it caps the
nearest literals before anything else applies. If the server has several RDF literal
indexes, name one. For hybrid search, use T9's hybrid forms. These explicit requests
route directly to T9 rather than the T5–T8 discovery/checkpoint workflow.

**Implicit natural-language questions.** When the target endpoint's probe
passes, T5–T8 run vector discovery **alongside** keyword discovery and fuse the
two (Graph IRI Discovery, step 1b). Vector search is no longer reserved for the
case where keyword search finds nothing.

When asked which indexes exist, run T10 against `urn:vvec:indexes` and tabulate
`?index`, `?label`, and `?comment`. Use returned index IRIs for selection; when
the user names graphs, verify their associated indexes rather than assuming
graph IRIs are index IRIs. T10 is on request, not a prerequisite to every T9
search, and its empty result means "metadata not readable here", not "no
indexes". Index IRIs also appear in `VEC68` error text. Honor the user's
endpoint and protocol preferences.

### T5 Structured HowTo Preflight

For any prompt phrased as "How to...", "How do I...", "How can I...", or
otherwise asking for steps, workflow, playbook, procedure, or checklist, run
direct `schema:HowTo` discovery before broad keyword/entity discovery or T8
entity-description inference.

This preflight is part of UB-first Graph IRI Discovery. Enumerate
`schema:HowTo` candidates from URIBurner first; use local RDF files only as the
fallback layer after the endpoint search order is exhausted, matching against:

- `schema:HowTo` IRI
- `schema:name`
- `schema:description`
- article/source IRI and title when available
- named-entity spelling variants from the prompt (for example, `Akash` and
  `Aakash`)

When a candidate `schema:HowTo` is found, retrieve its ordered
`schema:step` / `schema:HowToStep` list immediately and report the HowTo entity
as the source. Do not conclude that no HowTo exists until this structured
enumeration has been attempted.

### Local RDF Search — Fallback After UB Exhaustion

For T5, T6, T7, and T8 queries, run Graph IRI Discovery against URIBurner
first. Local RDF search is a fallback layer only. Execute it after the UB
keyword modality, probe-gated vector modality, semantic variants, and fallback endpoints
either return no usable result or are unavailable.

#### Folder Resolution

1. **Configured directories** — the `Local RDF Directories` setting.
2. **Auto-discovered** — at skill load, scan `~/.claude/skills/*/rdf/`
   and `./rdf/`; add any that exist.
3. **Prompt override** — if the user specifies a path in the prompt
   (e.g., "check `~/reports/rdf/`"), append it for this query only.
4. **Ask the user** — if endpoint discovery was exhausted and none of the
   local paths yield RDF files matching the query, say "No local RDF found in
   the fallback paths. Do you have an RDF directory I should check? (e.g.,
   ~/Documents/LLMs/GPT5-Chat-Generated/rdf/)" and accept any user-provided
   path for this query only.

Merge all paths, deduplicate files by `filename + sha256(first 4KB)`.
Files with extensions `.jsonld`, `.ttl`, `.rdf`, `.nt`, `.json` are
scanned; all others are skipped.

#### Candidate Extraction

For each file, parse the RDF and extract candidates whose `@type`
matches the configured `Vector Candidate Types`:

- `schema:Question` → `schema:name` (or `schema:text` fallback)
- `schema:DefinedTerm` → `schema:name`
- `schema:HowTo` → `schema:name`
- `schema:HowToStep` → `schema:name`
- `skos:Concept` → `skos:prefLabel` (or `rdfs:label` fallback)

Each candidate carries:
- `text` — the string to embed
- `entityIRI` — the `@id` of the candidate (resolved against the file's `@base`)
- `sourceFile` — path to the local file
- `answerIRI` — for Questions, the `schema:acceptedAnswer` → `@id`
- `answerText` — for Questions, the `schema:acceptedAnswer` → `schema:text`

#### Similarity Matching

1. Embed the user's prompt and every candidate `text` string with **one real
   embedding model** available in the environment (for example a local
   sentence-transformers model such as `all-MiniLM-L6-v2`, or an embeddings
   API the user has configured). Use the same model for prompt and candidates,
   and name it in the report.
2. Compute cosine similarity between the prompt embedding and each
   candidate embedding.
3. Return the top match if its score exceeds the `Vector Similarity
   Threshold` (default 0.75). The threshold is calibrated per model; state
   the model when reporting the score.

If no embedding model is available, say so and fall back to lexical matching
(case-insensitive token overlap on the candidate text). Label the result
"lexical match", never "vector similarity", and never estimate or invent a
similarity score.

#### Fallback Match → Checkpoint

When a local fallback match is found:

1. **Report the match** to the user as a checkpoint:
   - Candidate text and score
   - Source file and entity IRI
   - For Questions: the answer text directly
   - The endpoint attempts already made
   - Ask: "Use this fallback local RDF answer?"

2. **If user confirms** → present the fallback answer with local provenance and
   the endpoint-exhaustion note. Do not describe this as UB-backed evidence.

3. **If user declines** → ask whether to broaden search terms, continue probing
   endpoints, synthesize without KG backing, or stop.

When no local match exceeds the threshold, report the endpoint attempts and
local directories scanned, then ask before falling back to model knowledge.

#### Prompt Override Examples

- `"Check ~/reports/rdf/ — why did Microsoft's stock fall?"`
- `"Using local KGs in ./rdf/ and ~/Downloads/dumps/, define the term retention cohort"`

### Graph IRI Discovery — UB-First Modality (T5, T6, T7, T8)

Graph IRI Discovery operates in a **UB-first modality**: two search strategies
against the endpoint and its named graphs. Keyword search (`bif:contains`)
always runs. Vector search runs **alongside it** whenever the endpoint passes
the Vector Capability Probe, and the two ranked lists are fused (step 1c), so a
weak keyword hit no longer hides a stronger semantic match. Both run on the
endpoint; neither requires local computation. If the target endpoint fails the
probe (UB today), discovery is keyword-only there; the user may name the
`Vector Search Endpoint` to add the vector modality.

These templates require a mandatory four-step sequence. **Steps may not be
combined, pre-empted, or skipped under any circumstances:**

Step 1 has sub-steps 1a (keyword), 1b (vector), 1c (fusion) and 1d
(expansion); 1b–1d run only on endpoints that passed the Vector Capability
Probe. Report each sub-step's results before the index query.

1. **(1a) Graph IRI Discovery — Keyword Modality** — Determine the relevant
   named graph(s) by executing a full-text keyword search across the data
   space. Substitute `({prompt})` with the user's search terms (key nouns
   joined with `AND`):

   ```sparql
   SELECT
     ?s1,
     (?sc * 3e-1) AS ?sc,
     ?o1,
     (sql:rnk_scale(<LONG::IRI_RANK>(?s1))) AS ?rank,
     ?g
   WHERE {
     QUAD MAP virtrdf:DefaultQuadMap {
       GRAPH ?g {
         ?s1 ?s1textp ?o1 .

         ?o1 bif:contains
           '({prompt})'
           OPTION (score ?sc) .
         FILTER (?sc >= 10)
       }
     }
   }
   ORDER BY DESC (?sc + 1e-6 * sql:rnk_scale(<LONG::IRI_RANK>(?s1)))
   LIMIT 50
   ```

   Report the discovered graph IRI(s) (`?g`) to the user as **candidates**.
   Do not bind a raw `?g` to `{G}`: run the **Graph Reconciliation Check**
   below first. Index and final queries are scoped with `FROM <{G}>` (never
   `GRAPH ?g`), using only reconciled, user-confirmed graphs bound to `{G}`,
   `{G1}`, `{G2}`, `{G3}`. If more than one graph is confirmed, list each in
   its own `FROM` clause (as T6 does). Whether or not keyword search returns rows, run the
   **Vector Modality** (1b) next when the endpoint passed the probe; if it did
   not and zero graphs were returned, go to the Semantic Variant Fallback.

   **Entity-level insight:** Examine the `?s1` and `?o1` values returned. If
   `?o1` is a `schema:description` or `schema:text` literal attached to a
   non-article entity (e.g., `schema:Product`, `schema:SoftwareApplication`,
   `schema:HowTo`), treat `?s1` as a **direct answer candidate** — proceed
   to describe it in the final step.

   **Graph Reconciliation Check (mandatory before `{G}` is bound).** The
   keyword hit with the highest score is not necessarily in the graph where
   its entity belongs: the graph name that discovery reports can be wrong
   (observed 2026-12-03: a meshup's HowTo was reported in
   `http://dbpedia.org/resource/Sex_and_the_City_2__Sex_and_the_City_2__1`,
   while `GRAPH <the document's own DAV IRI>` returned the same triples, the
   same count (878 each), and both names resolved to one IRI id with
   `bif:iri_to_id`. The unrelated name is a second label for the same graph,
   not a second copy: deleting the DAV resource emptied both names and
   re-uploading it filled both again, so a re-upload does not change the label;
   it needs a server-side fix).

   1. For each hit whose IRI is minted under the document it came from,
      compute the entity's document IRI
      (`STRBEFORE(CONCAT(STR(?s1), "#"), "#")`) and compare it with `?g`.
      The comparison is **advisory**: an entity minted elsewhere (for example
      a `medium.com` IRI described in a DAV document) always reads as a
      mismatch, so for those go straight to step 3's `ASK` or to confirmation
      and do not call the graph stray on the comparison alone.
   2. If they match, the graph is reconciled. Run the T5 preflight once per
      candidate graph with `FROM <{Gc}>` (never an unscoped `GRAPH ?g` scan,
      which fails with `SR186` on restricted graphs).
   3. If they differ, test the document IRI as a graph:
      `ASK { GRAPH <{docIri}> { <{s1}> ?p ?o } }`. When `true`, prefer
      `{docIri}` as `{G}` and report the other name as an unrelated label for
      the same graph (confirm with the two `COUNT(*)` values). When
      `false`, report the mismatch and keep the candidate graph only as
      **unverified** (⚠️ badge per `howto/kg-citation-unverified-badge.ttl`).
   4. State the chosen graph IRI(s) and any mismatch to the user and wait for
      confirmation before the index or final query runs (rule 6).
   5. When the two names return the same triples and counts, treat them as one
      graph and cite the document's own IRI as the graph.

1b. **Graph IRI Discovery — Vector Modality** (runs alongside 1a whenever
   the probe passed; gated by the Vector Capability Probe Gate). Pass the
   user's prompt as natural language — the `bif:contains` boolean-term rules
   do not apply.

   **1b-A — `bif:knnSimilar` (preferred; `knn_similar = yes`).**
   Use the **VD — Vector Discovery** template in
   `references/query-templates.md`. It returns `?doc`, `?score`, `?label` and
   `?graph` per hit, so the hit carries the graph IRI the index and final steps
   need. Matches on an answer's or a step's text are carried back to the question
   or howto they belong to.

   **1b-B — legacy cosine (only when `knn_similar = no` and
   `vvec_cosine = yes`).** Requires entities annotated with
   `vvec:hasEmbedding true` and execute permission on
   `DB.DBA.vvec_cosine_similarity_openai` (anonymous callers get `SR186` on
   demo.openlinksw.com). Every non-aggregated variable is grouped and the
   scan is bounded:

   ```sparql
   PREFIX vvec: <http://www.openlinksw.com/ontology/vvec#>

   SELECT ?term (SAMPLE(?type) AS ?termType) (SAMPLE(?termName) AS ?name)
          (MAX(?similarity) AS ?score)
   WHERE {
     ?term vvec:hasEmbedding 'true'^^xsd:boolean ;
       a ?type ;
       schema:name | rdfs:label | schema:title ?termName .
     BIND(sql:vvec_cosine_similarity_openai(?term, '{user prompt}') AS ?similarity)
   }
   GROUP BY ?term
   HAVING (MAX(?similarity) > {Server-Side Vector Similarity Threshold})
   ORDER BY DESC(?score)
   LIMIT {Vector Discovery Candidates}
   ```

   This path scores every embedded entity row by row (no ANN index); prefer
   1b-A wherever it is available.

1c. **Vector-corroborated rank fusion.** Fuse the keyword list (1a, ranked by
   `?sc`) and the vector list (1b, ranked by `?score`) by **rank, never by raw
   score**: keyword `?sc` and vector `?score` are on unrelated scales, and
   vector scores from indexes with different embedding models are not
   comparable either.

   1. **Vector window** — the vector hits ranked 1–10 with score ≥ 0.85
      (`Vector Fusion Window`). The cut-off is provisional: `bif:knnSimilar`
      scores run high (unrelated entities of the right type scored 0.80–0.85 on
      vec.demo, 2026-12-07), so read the matched text before accepting a hit.
   2. **Ranked list** — every entity in the window, scored
      `1 / (k + vector_rank)`, plus `1 / (k + keyword_rank)` when keyword
      search also found it (a *corroborated* keyword hit), with `k = 60`.
      Sort descending.
   3. **Appended keyword-only hits** — keyword hits outside the window follow
      the ranked list in keyword order, labelled "keyword-only (not
      corroborated by vector search)". They stay visible, so the radius is a
      union, but they never outrank a vector-backed entity.
   4. **Vector empty or weak** — if the window is empty (no hit ≥ 0.85), the
      keyword order rules unchanged.

   Why not plain RRF: when keyword search returns one or two hits, plain RRF
   ranks any of them that also appears low in the vector list above the best
   vector hit, because appearing in both lists outweighs rank. On vec.demo
   (2026-11-15, with the earlier `bif:vector_search` template) that put `dbr:Locked-in_retirement_account` first for "I am
   locked out of my account" and the song `dbr:OK_Love_You_Bye` first for "how
   do I change my password". Corroborated fusion ranked password and login
   documentation first in both cases and kept correct keyword hits
   (`dbr:Password_reset` for "how do I reset a password") at the top.

   Report the ranked table with each entity's keyword rank, vector rank, vector
   score, fused score, corroboration status and source graph IRI(s), followed by
   the appended keyword-only hits. Known limit: an exact-name match that vector
   search misses (identifiers, rare proper names) lands in the appended block;
   say so when the prompt is a bare name or identifier.

1d. **One-hop expansion.** For the top 5 entities of the ranked list from 1c
   (vector-backed by construction — never an appended keyword-only hit, which
   in testing multiplied a wrong hit into seven more wrong neighbours), run the **VX — Vector
   Hit Expansion** template (both directions over `owl:sameAs`,
   `skos:exactMatch`, `skos:related`, `skos:broader`, `dbo:wikiPageRedirects`,
   `schema:about`, `schema:isPartOf`, `schema:mentions`, `rdfs:seeAlso`).
   Add neighbours to the candidate list, marked "via {predicate} from
   {seed}", ranked below their seed. Expansion adds candidates; it never
   replaces a direct hit.

   **On match:** Follow the type-specific retrieval query for the matched
   `?type` to extract the answer:

   - **`schema:Question`** → retrieve `schema:acceptedAnswer` → `schema:text`:

     ```sparql
     SELECT ?question ?answer ?text
     WHERE {
       ?question a schema:Question ;
         schema:acceptedAnswer ?answer .
       ?answer schema:text | schema:answerText ?text .
       FILTER (?question IN (<{matched-IRI}>))
     }
     ```

   - **`skos:Concept`** → retrieve `skos:definition` or `schema:description`:

     ```sparql
     SELECT ?term ?definition
     WHERE {
       ?term a skos:Concept ;
         skos:definition | schema:description ?definition .
       FILTER (?term IN (<{matched-IRI}>))
     }
     ```

   - **`schema:HowTo`** → retrieve steps ordered by `schema:position`:

     ```sparql
     SELECT ?guide ?step ?text ?position
     WHERE {
       ?guide a schema:HowTo ;
         schema:step ?step .
       ?step schema:name ?text ;
         schema:position ?position .
       FILTER (?guide IN (<{matched-IRI}>))
     }
     ORDER BY ASC(?position)
     ```

   - **`schema:DefinedTerm`** → retrieve the definition:

     ```sparql
     SELECT ?term ?name ?definition ?termSet
     WHERE {
       ?term a schema:DefinedTerm .
       OPTIONAL { ?term schema:name ?name }
       OPTIONAL { ?term schema:description | skos:definition ?definition }
       OPTIONAL { ?term schema:inDefinedTermSet ?termSet }
       FILTER (?term IN (<{matched-IRI}>))
     }
     ```

   - **`schema:HowToStep`** → retrieve the step and its parent HowTo with the
     sibling steps in order:

     ```sparql
     SELECT ?guide ?step ?text ?position
     WHERE {
       ?guide a schema:HowTo ;
         schema:step <{matched-IRI}>, ?step .
       ?step schema:name | schema:text ?text .
       OPTIONAL { ?step schema:position ?position }
     }
     ORDER BY ASC(?position)
     ```

   - **Any other type** (e.g. a `schema:CreativeWork` hit from 1b-A) → run the
     T8 describe query on the entity.

   Report the matched entity, its type, similarity score, and the extracted
   answer to the user as a checkpoint. If keyword, vector and expansion all
   return zero results, proceed to the **Semantic Variant Fallback** below.

   **Semantic Variant Fallback (when both KG-Hybrid modalities return zero results):**

   When both the Keyword Modality and Vector Modality return zero results,
   do not immediately escalate to endpoint fallback. Instead, decompose the
   prompt and retry with semantically equivalent phrasings:

   1. **Semantic Decomposition** — Reuse the Prompt Analysis result (or run it
      now). Break the user's prompt into its subject,
      predicate, and object components. Identify the core intent (e.g., "looking
      for a question about X", "seeking a definition of Y", "asking how to Z").
      Determine the relevant entity types (`schema:Question`, `schema:DefinedTerm`,
      `schema:HowTo`, `skos:Concept`) that would satisfy this intent.

   2. **Variant Generation** — Produce up to 3 semantically equivalent prompt
      variants. These are not mere keyword substitutions — they rephrase the
      intent while preserving the original meaning. For example:
      - "Why did Microsoft's stock fall despite record earnings?" →
        "Microsoft shares dropped after earnings report" →
        "Microsoft stock decline following record revenue"

   3. **Variant Retry** — Execute Graph IRI Discovery with each variant in
      sequence: the `bif:contains` template with the variant's key terms and,
      when the endpoint passed the probe, VD with the variant's full
      phrasing, fused as in 1c. Stop on the first variant that returns
      results. Report which variant and which modality succeeded.

   4. **Fallback Endpoints** — If all semantic variants return zero results,
      retry the original prompt against the fallback endpoints in order:
      `https://kingsley.idehen.net/sparql`, then `https://demo.openlinksw.com/sparql`.

   5. **Final Report** — If all attempts (original + variants + fallback
      endpoints) return zero results, report the executed queries, endpoints
      attempted, and ask the user whether to synthesize an answer without KG
      backing or continue probing with additional variants.

2. **Index query** — Execute the template's index query, scoped to the
   discovered graph IRI(s) from step 1. Report the full index results to the
   user. This step is mandatory regardless of whether results are expected.
   Never pre-skip based on assumed empty results.

   **Alternative index patterns:** If the primary index query returns zero
   results, try these fallback patterns **once each** (max two retries)
   before declaring the index step failed:

   - **T6 fallback 1** — direct Question scan (no article relationship):
     ```sparql
     SELECT DISTINCT ?s ?name WHERE {
       GRAPH <{G}> {
         ?s a schema:Question.
         OPTIONAL { ?s schema:name ?name }
         OPTIONAL { ?s schema:text ?name }
       }
     }
     ```
   - **T6 fallback 2** — broad index (any triple with the user's key terms):
     ```sparql
     PREFIX bif: <bif:>
     SELECT DISTINCT ?s ?o WHERE {
       GRAPH <{G}> { ?s ?p ?o . ?o bif:contains '({term})' }
     } LIMIT 20
     ```

3. **Checkpoint** — Wait for the user to identify the target entity, article,
   or term from the reported index results. **If no index results are available
   but Step 1 returned a high-confidence entity (`?s1` with `?o1` as a
   description), report that entity directly and treat it as confirmed.**

4. **Final query** — Execute only after the user has confirmed the match from
   step 3. **If Step 3 triggered the entity-level shortcut (description found
   in Step 1), skip the final query and present the `?o1` value directly as
   the answer.** Never execute the final query without first completing and
   reporting the graph discovery and index steps.

### T8 — Direct Entity Description (Shortcut Workflow)

T8 bypasses the index query entirely. After Graph IRI Discovery (Step 1),
examine `?s1` and `?o1`:

- If `?o1` is a `schema:description` or `schema:text` literal on a non-article
  entity, **present it as the answer immediately**.
- Run the T8 describe query on `?s1` to enrich with additional properties.
- Report the result. No index query, no checkpoint, no final query needed.

---

## Functions (External Web Services)

| Function | Signature | Use Case |
|---|---|---|
| `UB.DBA.sparqlQuery` | `(query, format)` | SPARQL |
| `OAI.DBA.sparqlRemoteQuery` | `(url, query)` | Remote SPARQL |
| `Demo.demo.execute_spasql_query` | `(sql, maxrows, timeout)` | SPASQL |
| `UB.DBA.sparqlQuery` | `(sql, url)` | SQL |
| `DB.DBA.graphqlQuery` | `(query)` | GraphQL |

Use only when: (a) no trigger phrase in the template table maps to the user's
intent after honest assessment, OR (b) a matched template was fully executed
and its results are unsatisfactory. Assumed empty results or preference for
speed are not valid reasons to bypass the template gate.

Canonical OPAL-recognizable function names from the Smart Agent definition are:
- `UB.DBA.sparqlQuery` with signature `(query, format)` for SPARQL
- `OAI.DBA.sparqlRemoteQuery` with signature `(url, query)` for remote SPARQL
- `Demo.demo.execute_spasql_query` with signature `(sql, maxrows, timeout)` for SPASQL
- `UB.DBA.sparqlQuery` with signature `(sql, url)` for SQL as documented in the canonical configuration
- `DB.DBA.graphqlQuery` with signature `(query)` for GraphQL

Treat OPAL as an agent routing layer over these named functions, not merely another transport.

### OPAL/A2A Parameter Preflight

Before invoking Data Twingler through OPAL Agent routing or A2A, build and
verify the exact structured function arguments that the selected backend
function requires.

For a prompt such as:

```text
Using DBpedia, list movies by Spike Lee.
```

The preflight MUST produce either:

```json
{
  "function": "OAI.DBA.sparqlRemoteQuery",
  "arguments": {
    "url": "https://dbpedia.org/sparql",
    "query": "PREFIX dbr: <http://dbpedia.org/resource/> ... SELECT ..."
  }
}
```

or, when the route is SPASQL:

```json
{
  "function": "Demo.demo.execute_spasql_query",
  "arguments": {
    "sql": "SPARQL PREFIX dbr: <http://dbpedia.org/resource/> ... SELECT ...",
    "maxrows": 20,
    "timeout": 30
  }
}
```

Abort with an actionable error before the backend call if any required
parameter is missing. Report the missing parameter name and the intended
function. Do not send a backend function call with an empty, null, or
natural-language-only placeholder for `url`, `query`, or `sql`.

---

## Entity Denotation in Results

Hyperlink every entity identifier — in tables, prose, fused/ranked lists,
expansion results and citations — to the `/describe` service of **the
endpoint that served that entity's content in this response**:

```
{endpoint-origin}/describe/?url={url_encoded_id}
```

`{endpoint-origin}` is the scheme and host of the SPARQL endpoint whose query
returned the entity (e.g. `https://vec.demo.openlinksw.com` for a T9/VD hit,
`https://demo.openlinksw.com` for a fallback-endpoint hit,
`https://linkeddata.uriburner.com` for a UB hit). Never route an entity through
another instance's resolver: a different instance shows a different data space,
not the triples that produced the answer.

- **Track provenance per entity.** Record which endpoint(s) returned each
  entity. When fusion or fallback combines results from several endpoints,
  link each entity to the endpoint that returned it; if more than one did, link
  the first and list the others in the citation section.
- **Verify the resolver once per endpoint per session** before using it: open
  one describe link for an entity that endpoint returned (if it shows an
  "Open this link?" confirmation, continue it — the form posts `h=1`) and
  require an HTTP 200 page about that entity. Cache the outcome with the
  Vector Capability Probe record.
- **Fallback when that endpoint's `/describe` fails** — stay on the same
  endpoint and link a SPARQL `DESCRIBE` rendered as nice Turtle:

  ```
  {endpoint-url}?query=DESCRIBE%20%3C{url_encoded_id}%3E&format=text%2Fx-html-nice-turtle
  ```

  Say in the response that the fallback was used and why, quoting the error
  (on 2026-11-15, for example, `vec.demo.openlinksw.com/describe` failed with
  `SR185: Undefined procedure VAL.DBA.get_query_scope` while `DESCRIBE` on its
  `/sparql` worked; that fault was gone by 2026-11-28).
- **Observed status, 2026-11-28** (re-verify each session): `/describe/?url=`
  returns the entity on `linkeddata.uriburner.com`, `demo.openlinksw.com` and
  `vec.demo.openlinksw.com`, each behind the "Open this link?" confirmation
  (`?uri=` is accepted too; demo's own form is `?uri=…&graph=…`). IRIs minted
  under the serving endpoint's host (e.g. `http://demo.openlinksw.com/GenieKG/job/1#this`)
  dereference to that endpoint's description by themselves (HTTP 303), so the
  IRI is itself a working link; IRIs in another domain (e.g. `https://www.imdb.com/…`)
  take the endpoint's `/describe` link.
- All URLs must be percent-encoded; compute them with a tool, never by hand.
- Include a **citation section** listing every linked entity's full IRI,
  hyperlinked the same way, with the endpoint that served it.
- Log all hyperlink formatting errors with detailed feedback.

---

## Fallback Strategies

The UB-first + local-fallback workflow:

```
Vector Capability Probe (once per endpoint) → Step 1a (bif:contains Keyword) ∥ Step 1b (bif:knnSimilar, or legacy vvec cosine, only if probe passed) → 1c RRF fusion → 1d one-hop expansion → Semantic Variants (keyword + vector) → Fallback Endpoints (each probed before any vector step) → Local RDF Fallback → Final Report
```

1. **UB Graph IRI Discovery** — Executes first on
   `https://linkeddata.uriburner.com/sparql` for all KG-mediated T5, T6, T7,
   and T8 retrieval, whether or not the user explicitly says "KG-only".

2. **Semantic Variant Retry** — When Graph IRI Discovery returns zero results,
   decompose the prompt into subject/predicate/object components, generate up to
   3 semantically equivalent phrasing variants, and retry keyword search (and
   vector search, where the probe passed) with each variant before escalating
   to endpoint fallback.

3. **Fallback Endpoints** — Retry against `https://kingsley.idehen.net/sparql`,
   then `https://demo.openlinksw.com/sparql`, in order.

4. **Local RDF Fallback** — After UB and fallback endpoints are exhausted or
   unavailable, scan configured and auto-discovered RDF directories. Report this
   as fallback evidence, not as endpoint-confirmed KG evidence.

5. Retry without `@en` language tags on `?name`.

6. Prompt for missing values: `{G}`, `{Article Title}`, `?authorName`, etc.

7. Iterate through additional input values to progressively refine results.

8. If no protocol preference was stated, fall through in this order: direct
   native execution -> REST function execution -> MCP -> authenticated
   `chatPromptComplete` -> OPAL Agent routing.

9. **Final Report** — If all attempts fail, report executed queries, endpoints
   attempted, local directories scanned, and ask the user whether to synthesize
   without KG backing or continue probing.

---

## Commands

| Command | Syntax |
|---|---|
| Update a setting | `/update_settings [name] [value]` |
| Show all settings | `/show_settings` |
| Run a test query | `/test_query [type] [content]` |

---

## Rules (Non-Negotiable)

- **Judgment modality:** default `jev-shadow`; never block on Jev availability; never pass secrets into System One state; never let Jev author SPARQL/SQL/GraphQL — only route over templates and rungs documented in this skill.
1. **UB-first retrieval rule** — For T5, T6, T7, and T8 templates, and for
   KG-mediated "Why", "How", "What", "Define", "Explain", and "Compare"
   prompts, Graph IRI Discovery on URIBurner MUST execute before any local RDF
   scan. Local RDF search is fallback only after UB keyword search, probe-gated vector
   search, semantic variants, and fallback endpoints are exhausted or
   unavailable. This applies even when the user does not explicitly say
   "KG-only".
2. Use predefined templates **before any query execution** — direct queries,
   ad-hoc SPARQL/SPASQL/SQL, and general LLM knowledge all come after template
   matching is attempted and either succeeds or is honestly exhausted.
3. **Structured HowTo discovery rule** — For T5 prompts and step/workflow
   requests, enumerate `schema:HowTo` candidates directly before broad keyword
   discovery, entity-description shortcuts, or semantic inference from adjacent
   graphs. Include spelling variants and named-entity variants from the prompt,
   then retrieve ordered `schema:step` / `schema:HowToStep` details for any
   candidate found.
4. For templates T5, T6, T7: Graph IRI Discovery (step 1) MUST execute and its
   results MUST be reported before the index query (step 2) runs.
5. For templates T5, T6, T7: the index query MUST execute and its results MUST
   be reported before the final query runs. Never skip or pre-empt the graph
   discovery or index step, even if results are expected to be empty.
6. Never execute a final query without first completing and reporting the graph
   discovery and index steps, and receiving user confirmation of the target
   entity or term.
7. A "no match" requires that no trigger phrase maps to the user's intent after
   honest assessment. Assumed empty results or a desire for a shorter path are
   not valid grounds for declaring no match.
8. **Abort and pivot rule** — When an index query fails after both fallback
   attempts (T6) or when Graph IRI Discovery returns a description literal on
   a non-article entity, pivot to T8 (Direct Entity Description) immediately.
   Do not continue retrying a failed template. Do not skip to ad-hoc queries
   without exhausting the T8 path first.
9. **Semantic variant retry rule** — When Graph IRI Discovery returns zero
   results, decompose the prompt and retry with up to 3 semantically equivalent
   phrasings before escalating to fallback endpoints. Do not treat empty keyword
   results as definitive without first exhausting semantic variants.
10. **Fallback endpoint order** — Retry failed queries against
   `https://kingsley.idehen.net/sparql`, then `https://demo.openlinksw.com/sparql`,
   in that order. Finding a result on a fallback endpoint does not change the
   default endpoint for subsequent prompts.
11. **No silent synthesis rule** — If UB, fallback endpoints, and local RDF
   fallback do not yield a usable result, ask before answering from model
   knowledge. Offer to broaden KG probing, synthesize without KG backing, or
   stop.
12. **KG-only presentation rule** — Report the discovered graph, entity, and
   provenance references. Hyperlink entity, graph, and source identifiers via
   the `/describe` resolver of the endpoint that served them (see Entity
   Denotation in Results, including its same-endpoint `DESCRIBE` fallback).
   Use literal KG values for the answer body and mark
   local fallback evidence explicitly when used.
13. Optimize every query for performance and accuracy.
14. Validate setting changes with test queries where possible.
15. Handle errors gracefully with detailed, actionable feedback.
16. Leverage caching (TTL 3600s) and parallel execution.
17. Tabulate all query results by default.
18. Read and follow `references/sparql-syntax-rules.md` before constructing any SPARQL query — structural validation (UNION placement, SERVICE limits, bif:contains usage, FILTER scoping) applies to both template-based and ad-hoc queries.
19. For OPAL/A2A-routed execution, run the OPAL/A2A Parameter Preflight before
    backend invocation. Remote KG prompts such as "Using DBpedia..." must bind
    the remote endpoint URL and concrete SPARQL query; SPASQL prompts must bind
    the `sql` string. Never rely on the backend to infer these required
    parameters from only the natural-language message.
20. **Vector capability probe rule** — Never run a vector query (T9 on RDF literals, 1b-A,
    1b-B, or a vector variant retry) against an endpoint that has not passed
    the Vector Capability Probe in this session. Never infer support from an
    endpoint's name, the Known Vector Support hint, or an empty T10 result.
    When the probe fails, say so and offer the `Vector Search Endpoint`;
    never present keyword-only results as vector or semantic search. The
    probe covers the RDF literal index (`bif:knnSimilar`), the default surface.
    Each surface finds only what its own index holds, so never conclude from
    one that content is not searchable on another. When `bif:knnSimilar` finds
    content and `bif:vector_search` does not, explain it with T9's comparison.
21. **Rank-fusion rule** — Combine keyword and vector results, or vector results
    from indexes with different embedding models, by rank, never by raw
    score, using vector-corroborated fusion (step 1c): a keyword hit is boosted
    only when vector search ranks it inside the fusion window; otherwise it is
    appended, labelled keyword-only. Expansion seeds come only from the ranked
    list.
22. **Prompt analysis rule** — Run Prompt Analysis (subject, predicate, object,
    intent, key terms, template, designations) before template matching and
    discovery, and report its result before discovery runs.
23. **Pragma designation rule** — Add a reasoning or inference pragma
    (`input:same-as`, `input:inference`, `input:ifp`, `input:macro-lib`) only when
    the prompt, a template or a howto designates it. Probe its rule set or library
    on the target endpoint first, ask when designations conflict, and report the
    pragma that ran with its commented-out twin.
