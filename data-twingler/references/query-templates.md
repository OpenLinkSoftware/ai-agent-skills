# Data Twingler — Query Templates Reference

Placeholders: `{G}` = graph IRI, `{E}` = endpoint IRI,
`{Name}` = matched name from index step, `{Article Title}` = article title.

**Pragmas:** T3 carries `DEFINE input:inference`. T5–T8 run plain unless the
prompt, a template or a howto designates a reasoning or inference pragma
(`input:same-as`, `input:inference`, `input:ifp`, `input:macro-lib`); a
designated pragma goes on the first line, above any `PREFIX` lines. See
*Reasoning and Inference Pragmas* in SKILL.md.

**Language tags:** stored literals usually carry `@en`, so a plain-literal
pattern (`schema:name "{Name}"`) or an equality test (`?name = "{Name}"`)
matches nothing. Bind the value to a variable and compare `STR(?v) = "…"`,
as the templates below do. Never write `"{Name}"` or `"{Article Title}"`
directly in a triple pattern.

**Graph scoping (T5–T8):** index and final queries scope with
`FROM <{G}>`, never `GRAPH ?g`. `{G}` (and `{G1}`, `{G2}`) must be a graph
confirmed by the Graph Reconciliation Check in SKILL.md step 1a, not a raw
`?g` returned by keyword discovery.

For 2-step templates (T5, T6, T7):
1. Run the **index query** to get a list of `?name` values.
2. Similarity-match the user's input to the closest `?name`.
3. Assign the match to `{Name}` and run the **final query**.
4. If prompt has multiple items, use `FILTER(?name IN ("a","b",...))`.

---

## T1 — Entire Data Space Exploration

**Trigger:** "Provide a starting point for exploring this Data Space"

```sparql
SPARQL
SELECT (SAMPLE(?s) AS ?EntityID) (COUNT(*) AS ?count) (?o AS ?EntityTypeID) (?g AS ?kg)
WHERE { GRAPH ?g { ?s a ?o. } }
GROUP BY ?o ?g
HAVING (COUNT(*) > 20000)
ORDER BY ASC(?g) DESC(?count)
LIMIT 50
```

---

## T2 — Specific Knowledge Graph Exploration

**Trigger:** "Provide a starting point for exploring knowledge graph {G}"
**Hint:** If `{G}` not provided, bind to `?g`.

```sparql
SPARQL
SELECT (SAMPLE(?s) AS ?EntityID) (COUNT(*) AS ?count) (?o AS ?EntityTypeID)
WHERE { GRAPH {G} { ?s a ?o. } }
GROUP BY ?o
ORDER BY DESC(?count)
LIMIT 50
```

---

## T3 — KG Exploration with Reasoning & Inference

**Trigger:** "Explore knowledge graph {G} with reasoning & inference applied"

```sparql
SPARQL DEFINE input:inference "urn:rdfs:subclass:subproperty:inference:rules"
SELECT (SAMPLE(?s) AS ?EntityID) (COUNT(*) AS ?count) (?o AS ?EntityTypeID)
WHERE { GRAPH {G} { ?s a ?o. } }
GROUP BY ?o
ORDER BY DESC(?count)
LIMIT 50
```

---

## T4 — Remote Endpoint KG Exploration (SPARQL-FED via SPASQL)

**Trigger:** "Using the endpoint {E}, explore the knowledge graph {G}"

```sparql
SPARQL
SELECT ?s ?count ?o
WHERE {
  SERVICE <{E}> {
    SELECT ?s (COUNT(?s) AS ?count) ?o
    WHERE { GRAPH <{G}> { ?s a ?o . } }
    GROUP BY ?s ?o
    ORDER BY DESC(?count)
    LIMIT 50
  }
}
```

---

## T5 — How-To Oriented Exploration (2-step)

**Trigger:** "How to {User Input}"

### Step 0.5 — Structured HowTo preflight (before broad discovery)

For T5 prompts, first enumerate `schema:HowTo` nodes directly. Match against
the HowTo IRI, name, description, and any known source/article text. Include
named-entity spelling variants from the prompt (for example, `Akash` and
`Aakash`) in `{term1}`, `{term2}`, etc.

Run this **once per candidate graph `{Gc}`**: each `?g` that Graph IRI
Discovery (SKILL.md, step 1a) returned, plus each hit's document IRI. Scoping
with `FROM <{Gc}>` rather than scanning `GRAPH ?g` across the data space keeps
the query away from restricted graphs (an unscoped scan on linkeddata.uriburner.com
fails with `SR186: No permission to execute OAI.DBA.ASSISTANT_ID_TO_URI`) and
reports the graph it was asked about. `?graphCheck` compares `{Gc}` with the
hit's own document IRI. It is advisory: it suits entities minted under their
document's IRI and reads `MISMATCH` for an entity minted elsewhere (a medium.com
IRI described in a DAV document). Run the Graph Reconciliation Check and bind
`{G}` only to a confirmed graph. Every later query is scoped with `FROM <{G}>`.

```sparql
SPARQL
SELECT DISTINCT ?howto ?name ?description ?article ?articleTitle
       (STRBEFORE(CONCAT(STR(?howto), "#"), "#") AS ?docIri)
       (IF(STRBEFORE(CONCAT(STR(?howto), "#"), "#") = "{Gc}", "match", "MISMATCH") AS ?graphCheck)
FROM <{Gc}>
WHERE {
  ?howto a schema:HowTo.
  OPTIONAL { ?howto schema:name ?name }
  OPTIONAL { ?howto schema:description ?description }
  OPTIONAL {
    ?howto schema:isPartOf|^schema:hasPart ?article.
    OPTIONAL {
      ?article (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
    }
  }
  BIND(LCASE(CONCAT(
    STR(?howto), " ",
    COALESCE(STR(?name), ""), " ",
    COALESCE(STR(?description), ""), " ",
    COALESCE(STR(?article), ""), " ",
    COALESCE(STR(?articleTitle), "")
  )) AS ?searchText)
  FILTER (
    CONTAINS(?searchText, "{term1}") ||
    CONTAINS(?searchText, "{term2}") ||
    CONTAINS(?searchText, "{term3}")
  )
}
LIMIT 80
```

When this preflight finds a HowTo, retrieve its ordered steps before using
broad keyword/entity discovery:

```sparql
SPARQL
SELECT DISTINCT ?step ?position ?name ?text
FROM <{G}>
WHERE {
  <{HowToIRI}> schema:step ?step.
  ?step a schema:HowToStep.
  OPTIONAL { ?step schema:position ?position }
  OPTIONAL { ?step schema:name ?name }
  OPTIONAL { ?step schema:text ?stepText }
  OPTIONAL { ?step schema:itemListElement ?itemText }
  BIND(COALESCE(?stepText, ?itemText) AS ?text)
}
ORDER BY ASC(?position)
```

### Step 1 — Index query (build `?name` list)

```sparql
SPARQL
SELECT DISTINCT ?name
FROM <{G}>
WHERE {
  ?guide a schema:HowTo; schema:name ?name.
  OPTIONAL {
    ?article schema:hasPart ?guide;
             (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
    FILTER (STR(?articleTitle) = "{Article Title}")
    OPTIONAL { ?article schema:datePublished ?datePublished }
    OPTIONAL { ?article schema:author [schema:name ?author] }
  }
}
```

### Step 2 — Final query (after matching `{Name}`)

```sparql
SPARQL
SELECT DISTINCT ?guide ?name ?step ?position ?text ?article ?articleTitle ?publisher ?publisherName
FROM <{G}>
WHERE {
  ?guide a schema:HowTo; schema:step ?step.
  ?step schema:name ?text; schema:position ?position.
  ?guide schema:name ?name.
  FILTER (STR(?name) = "{Name}")
  OPTIONAL {
    ?article schema:hasPart ?guide;
             (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle;
             schema:publisher ?publisher.
    FILTER (STR(?articleTitle) = "{Article Title}")
    ?publisher schema:name ?publisherName.
  }
}
ORDER BY ASC(?position)
```

---

## T6 — Question-Oriented Exploration (2-step)

**Trigger:** "{Question}" in context of an article or graph

### Step 1 — Index query (multi-graph UNION)

```sparql
SPARQL
SELECT DISTINCT ?name
FROM <{G}>
FROM <{G1}>
FROM <{G2}>
WHERE {
  { OPTIONAL {
      ?article (schema:name | schema:headline | schema:title | rdfs:label) ?title ;
               (schema:hasPart | schema:mainEntity | schema:question) ?question.
      OPTIONAL { ?article schema:datePublished ?datePublished }
      OPTIONAL { ?article schema:author [schema:name ?author] }
      ?question a schema:Question; schema:name ?name.
  } }
  UNION
  { OPTIONAL {
      ?article (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle ;
               ((schema:hasPart | schema:articleSection))/((schema:mainEntity | schema:hasPart)) ?question.
      FILTER (STR(?articleTitle) = "{Article Title}")
      OPTIONAL { ?article schema:datePublished ?datePublished }
      ?question a schema:Question; schema:name ?name.
  } }
  UNION
  { OPTIONAL {
      ?article (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle ;
               (schema:hasPart/schema:hasPart) ?question.
      FILTER (STR(?articleTitle) = "{Article Title}")
      OPTIONAL { ?article schema:datePublished ?datePublished }
      ?question a schema:Question; schema:name ?name.
  } }
}
```

`{G}`, `{G1}` and `{G2}` are the **reconciled, user-confirmed** graph IRI(s)
from the Graph Reconciliation Check (SKILL.md, step 1a). Never bind them from
a raw `?g` hit. When only one graph was confirmed, drop the unused `FROM`
lines.

### Step 1 Fallback 1 — Direct Question scan (no article relationship)

If the primary index query returns zero results, try this pattern **once**:

```sparql
SPARQL
SELECT DISTINCT ?s ?name
FROM <{G}>
WHERE {
  ?s a schema:Question.
  OPTIONAL { ?s schema:name ?name }
  OPTIONAL { ?s schema:text ?name }
}
```

### Step 1 Fallback 2 — Broad index (key-term search)

If Fallback 1 also returns zero results, try this pattern **once** more:

```sparql
SPARQL
PREFIX bif: <bif:>
SELECT DISTINCT ?s ?o
FROM <{G}>
WHERE {
  ?s ?p ?o .
  ?o bif:contains '({term})'
}
LIMIT 20
```

### Step 2 — Final query (after matching `{Name}`)

The question and its accepted answer are required; the article and its
publisher are optional enrichment. Do not put the publisher in the same group
as the answer: an article without `schema:publisher` (the usual case for
generated collections) would otherwise discard the answer.

```sparql
SPARQL
SELECT DISTINCT ?question ?name ?answer ?answerText ?article ?articleTitle ?publisher ?publisherName
FROM <{G}>
FROM <{G1}>
FROM <{G2}>
WHERE {
  {
    ?question a schema:Question; schema:name ?name; schema:acceptedAnswer ?answer.
    FILTER (STR(?name) = "{Name}")
    ?answer schema:text ?answerText.
    OPTIONAL {
      ?article (schema:hasPart | schema:mainEntity | schema:question) ?question;
               (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
      FILTER (STR(?articleTitle) = "{Article Title}")
      OPTIONAL { ?article schema:publisher ?publisher. ?publisher schema:name ?publisherName }
    }
  }
  UNION
  {
    ?question a schema:Question; schema:name ?name; schema:acceptedAnswer ?answer.
    FILTER (STR(?name) = "{Name}")
    ?answer schema:text ?answerText.
    OPTIONAL {
      ?article ((schema:hasPart | schema:articleSection))/((schema:mainEntity | schema:hasPart)) ?question;
               (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
      FILTER (STR(?articleTitle) = "{Article Title}")
      OPTIONAL { ?article schema:publisher ?publisher. ?publisher schema:name ?publisherName }
    }
  }
  UNION
  {
    ?question a schema:Question; schema:name ?name; schema:acceptedAnswer ?answer.
    FILTER (STR(?name) = "{Name}")
    ?answer schema:text ?answerText.
    OPTIONAL {
      ?article (schema:hasPart/schema:hasPart) ?question;
               (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
      FILTER (STR(?articleTitle) = "{Article Title}")
      OPTIONAL { ?article schema:publisher ?publisher. ?publisher schema:name ?publisherName }
    }
  }
}
ORDER BY ASC(?name)
```

**Alternative final query** (when the Question uses `schema:text` instead of `schema:name`):

```sparql
SPARQL
SELECT DISTINCT ?question ?text ?answer ?answerText
FROM <{G}>
WHERE {
  ?question a schema:Question; schema:text ?text; schema:acceptedAnswer ?answer.
  FILTER (STR(?text) = "{Name}").
  ?answer schema:text ?answerText.
}
```

---

## T7 — Defined Terms Exploration (2-step)

**Trigger:** "Define the term {User Input}"

### Step 1 — Index query (build `?name` list)

```sparql
SPARQL
SELECT DISTINCT ?name
FROM <{G}>
WHERE {
  ?article schema:hasPart ?termSet;
           (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle.
  FILTER (STR(?articleTitle) = "{Article Title}")
  OPTIONAL { ?article schema:datePublished ?datePublished }
  OPTIONAL { ?article schema:author [schema:name ?author] }
  ?termSet a schema:DefinedTermSet; schema:hasDefinedTerm ?term.
  ?term schema:name ?name.
}
```

### Step 2 — Final query (after matching `{Name}`)

```sparql
SPARQL
SELECT DISTINCT ?term ?name ?desc ?article ?articleTitle ?publisher ?publisherName ?author ?authorName ?authorUrl
FROM <{G}>
WHERE {
  ?term a schema:DefinedTerm; schema:name ?name; schema:description ?desc.
  FILTER (STR(?name) = "{Name}")
  OPTIONAL {
    ?article schema:about ?term;
             (schema:name | schema:headline | schema:title | rdfs:label) ?articleTitle;
             schema:publisher ?publisher.
    FILTER (STR(?articleTitle) = "{Article Title}")
    ?publisher schema:name ?publisherName.
  }
  OPTIONAL {
    ?article schema:author ?author.
    ?author schema:url ?authorUrl; schema:name ?authorName.
  }
}
ORDER BY ASC(?name)
```

---

## T8 — Direct Entity Description (1-step, no index required)

**Trigger:** "What is {X}?", "Can you explain what {X} is?", "Tell me about {X}"
— when the Graph IRI Discovery step (Step 1) returns a `?s1` with `?o1` as a
`schema:description` or `schema:text` attached to a non-article entity type
(`schema:Product`, `schema:SoftwareApplication`, `schema:HowTo`, etc.)

### Execution

No index query is needed. The `?s1` IRI and `?o1` literal from Step 1 are the
answer. Run a follow-up describe query to enrich the result:

```sparql
SPARQL
SELECT DISTINCT ?p ?o
FROM <{G}>
WHERE {
  <{s1}> ?p ?o .
}
```

Present the `?o1` value from Step 1 as the primary answer, enriched with
additional properties from this describe query (features, type, brand, etc.).

---

## VP — Vector Capability Probe (mandatory before any vector step)

Run once per endpoint per session, before T9, VD, the legacy cosine path, or a
vector semantic-variant retry. Cache the outcome as the endpoint's capability
record (see the Vector Capability Probe Gate in `SKILL.md`).

**Probe 1 — `bif:knnSimilar`:**

```sparql
SELECT ?s ?sc
WHERE {
  ?s ?p ?o .
  ?o bif:knnSimilar "probe" OPTION (SCORE ?sc) .
}
LIMIT 1
```

Keep the `OPTION (SCORE ?sc)` clause. Without it, an endpoint that lacks
`bif:knnSimilar` treats it as an ordinary predicate and returns **0 rows with no
error**, which looks like support (observed on URIBurner, 2026-12-07).

| Response | Record |
|---|---|
| One or more rows | `knn_similar = yes` |
| `SP031` "Free-text options can be specified only for triple patterns with special predicates", or an `SP030` syntax error in the `OPTION` clause | `knn_similar = no` |
| `VEC96` (several RDF literal indexes) | `knn_similar = yes`, but every search must name an index; ask which |
| `VEC95` (no RDF literal index) | `knn_similar = no` |
| Empty result | `knn_similar = unknown`: the predicate compiles, but nothing readable is indexed. Report it |
| Timeout, TLS or network failure | `knn_similar = unknown`: report it; do not record `no` |

**Probe 2 — legacy cosine (only if Probe 1 says `no`):**

```sparql
PREFIX vvec: <http://www.openlinksw.com/ontology/vvec#>
ASK { ?t vvec:hasEmbedding true }
```

If `true`, call the function once on one embedded entity:

```sparql
PREFIX vvec: <http://www.openlinksw.com/ontology/vvec#>
SELECT ?t (sql:vvec_cosine_similarity_openai(?t, "probe") AS ?score)
WHERE { ?t vvec:hasEmbedding true }
LIMIT 1
```

A result means `vvec_cosine = yes`; `SR186` (no permission to execute) means
`vvec_cosine = auth-required`.

Observed (re-probe every session; these are hints only):

| Endpoint | Probe 1 (2026-12-07) | Probe 2 (2026-11-15) |
|---|---|---|
| `https://vec.demo.openlinksw.com/sparql` | yes | not needed |
| `https://demo.openlinksw.com/sparql` | no (`SP031`) | ASK true; function `SR186` → auth-required |
| `https://linkeddata.uriburner.com/sparql` | no (`SP031`) | — |

---

## VD — Vector Discovery (Graph IRI Discovery step 1b-A)

Used inside T5–T8 discovery, alongside the keyword query, when the endpoint's
`knn_similar = yes`. `{Type}` follows the route: `schema:Question` (T6),
`schema:HowTo` (T5), `schema:DefinedTerm` (T7). Verified on
vec.demo.openlinksw.com, 2026-12-07.

```sparql
SELECT ?doc (MAX(?sc) AS ?score) (SAMPLE(?n) AS ?label) (SAMPLE(?g) AS ?graph)
WHERE {
  {
    GRAPH ?g { ?doc ?p ?o . ?o bif:knnSimilar "{user prompt}" OPTION (SCORE ?sc, LIMIT {Vector Literal Pool}) . }
  }
  UNION
  {
    GRAPH ?g { ?ans ?p ?o . ?o bif:knnSimilar "{user prompt}" OPTION (SCORE ?sc, LIMIT {Vector Literal Pool}) . }
    ?doc schema:acceptedAnswer ?ans .
  }
  UNION
  {
    GRAPH ?g { ?st ?p ?o . ?o bif:knnSimilar "{user prompt}" OPTION (SCORE ?sc, LIMIT {Vector Literal Pool}) . }
    ?doc schema:step ?st .
  }
  ?doc a {Type} ; schema:name ?n .
}
GROUP BY ?doc
ORDER BY DESC(?score)
LIMIT {Vector Discovery Candidates}
```

`bif:knnSimilar` matches **literals**, so the best hit is often an answer's or a
step's text. The second and third branches carry such a hit back to its question
or howto. Example: "What goes wrong when joining two fact tables inflates
totals?" matches the text of an answer, and only the second branch returns its
question, "What is the chasm trap?".

For T8 (any type), use T9 instead, with `GRAPH ?g` added to return the graph.

---

## VX — Vector Hit Expansion (Graph IRI Discovery step 1d)

One hop, both directions, from the top fused seeds. Verified on
vec.demo.openlinksw.com. Declare every prefix — `dct:` and `dbo:` are not
predefined everywhere (`SP030 Undefined namespace prefix`).

```sparql
PREFIX dbo: <http://dbpedia.org/ontology/>
SELECT ?seed ?p ?n (SAMPLE(?l) AS ?label)
WHERE {
  VALUES ?seed { <{seed-IRI-1}> <{seed-IRI-2}> <{seed-IRI-3}> }
  { ?seed ?p ?n } UNION { ?n ?p ?seed }
  FILTER (isIRI(?n))
  FILTER (?p IN (owl:sameAs, skos:exactMatch, skos:related, skos:broader,
                 dbo:wikiPageRedirects, schema:about, schema:isPartOf,
                 schema:mentions, rdfs:seeAlso))
  OPTIONAL { ?n rdfs:label | schema:name ?l }
}
GROUP BY ?seed ?p ?n
LIMIT 50
```

---

## T9 — Vector / Hybrid Search

**Trigger:** "Vector search for {X}", "Semantic search for {X}",
"Hybrid search for {X}"

**Prerequisite (RDF literal index):** the endpoint passed VP Probe 1 in this
session. If not, say so and offer `https://vec.demo.openlinksw.com/sparql`. VP tests the RDF literal
index only; the other two surfaces report their own errors (below).

### Choose the surface

Virtuoso has three kinds of vector index. Choose by where the text is stored:

| The text is in | Surface | Query with | Returns |
|---|---|---|---|
| RDF literals, in any graph (**default**) | RDF literal index | `bif:knnSimilar` (SPARQL), `knnSimilar (O, …)` (SQL) | Triples whose object matches |
| RDF resources enrolled in a SPARQL vector index | SPARQL vector index | `bif:vector_search` | The enrolled subjects |
| A text column of a SQL table | SQL vector index | `X_SIMILAR`, `VECTOR_DISTANCE` | Table rows |

A surface finds only what its own index holds, so no result on one surface says
nothing about the others. Name the surface when reporting results. Overview:
[Virtuoso vector index](https://www.openlinksw.com/virtuoso/docs/vector-index/).

### RDF literal index — `bif:knnSimilar` (default)

```sparql
SELECT DISTINCT ?s ?o ?sc
WHERE {
  ?s ?p ?o .
  ?o bif:knnSimilar "What is the chasm trap?" OPTION (SCORE ?sc)
}
ORDER BY DESC (?sc)
LIMIT 20
```

Replace the example search text with the user's text, escaped as a SPARQL string
literal. Pass natural language: the boolean-term rules for `bif:contains` do not
apply. Return a table of entity, matching text and score.

Facts verified live on vec.demo.openlinksw.com (2026-12-07):

- **`bif:knnSimilar` goes on the object of a triple pattern**, as `bif:contains`
  does. It compares the text with stored literals.
- **The options are `INDEX <name>`, `LIMIT`, `SCORE ?var` and `DISTANCE ?var`.**
  Anything else, such as `ef_search`, fails with `SP031`.
- **`LIMIT` inside `OPTION` is the number of nearest literals** (default 100).
  It applies before every other pattern, filter and type test, so a typed query
  can return few rows or none. Raise it (500 is the VD default, 1000 works) rather
  than concluding there is no match. The outer `LIMIT` caps the rows returned.
- **Scores run high and are not a confidence level.** Nonsense text scored 0.89
  against its nearest literal. Judge by rank and by reading the matched text.
- **Scope with `FROM <{G}>`, `GRAPH ?g` or a type pattern**, all of which work.
- **Not with `bif:contains` on the same variable in one group:** `SP031`. Use
  hybrid form A or B below.

**Naming the index.** If a server has more than one RDF literal index, every search
must name one: `OPTION (INDEX <{IndexName}>, SCORE ?sc)`. Unnamed, it fails with
`VEC96`. SPARQL vector indexes do not count towards this. `VEC95` means there is
no RDF literal index, or none with that name.

**Troubleshooting** (documented known issues, neither reproduced on vec.demo on
2026-12-07):

- *Inside `OPTIONAL`*, binding the score can fail to compile (`SQ200`). Move
  `bif:knnSimilar` to the required part of the pattern.
- *The same score on every row* of a joined query: put
  `DEFINE sql:select-option "loop"` first.

**From SQL**, `knnSimilar` is a condition on column `O` of `DB.DBA.RDF_QUAD`:

```sql
SELECT TOP 20 id_to_iri (S) AS s, SIMILARITY
  FROM DB.DBA.RDF_QUAD
 WHERE G = iri_to_id ('{G}')
   AND knnSimilar (O, 'What is the chasm trap?')
 ORDER BY SIMILARITY DESC
```

Optional third and fourth arguments are the index name and k.

#### Worked example: set up, refresh and search

Only the search is needed where an RDF literal index already exists, as on vec.demo.

**1. Create the index** (a dba, once per server). It names no graphs, because it
covers the string literals in all of them. Unlike `CREATE VECTOR INDEX`, it also
fills the index:

```sql
DB.DBA.RDF_OBJ_VEC_INDEX_CREATE ('{IndexName}', '{model}');
```

**2. Refresh it** (a dba) after text has been added:

```sql
SELECT DB.DBA.RDF_OBJ_VEC_INDEX_REFRESH ('{IndexName}');
```

**3. Search it** (anyone). The graphs go in the query:

```sparql
SELECT DISTINCT ?s ?o ?sc
FROM <http://vec.demo.openlinksw.com/DAV/home/kidehen/blog2/bts-ossie-flights-virtuoso-demo-gpt-6-1.ttl>
FROM <http://vec.demo.openlinksw.com/DAV/home/kidehen/blog2/tabular-editor-ontology-vs-voice-meshup-claude_sonnet_5_5-1.ttl>
FROM <http://vec.demo.openlinksw.com/DAV/home/kidehen/blog2/databricks-composable-metrics-vs-voice-meshup-claude_opus_5_5-1.ttl>
WHERE {
  ?s ?p ?o .
  ?o bif:knnSimilar "What goes wrong when joining two fact tables inflates totals?"
     OPTION (SCORE ?sc, LIMIT 500) .
}
ORDER BY DESC (?sc)
LIMIT 5
```

On vec.demo (2026-12-07) the top result is the answer to "What is the chasm trap?",
at 0.898, though the prompt does not mention a chasm or a trap.

**Never run step 1 or 2 unasked:** they change the server. Do not create a second RDF
literal index where one exists, vec.demo included: every `bif:knnSimilar` query that
does not name an index would then fail with `VEC96`. Steps 1 and 2 follow the
documentation and have not been run.

Reference: [Vector search over RDF literals](https://www.openlinksw.com/virtuoso/docs/vector-index/knn-similar/).

### Hybrid search — two forms

**Form A — fused union (default; widens recall).** Run T9 and the keyword
query separately, then fuse by rank, never by raw score, using the
vector-corroborated fusion in `SKILL.md` step 1c. Entities found by either
search are kept. Report keyword rank, vector rank, vector score, fused score and
corroboration status per entity.

**Form B — vector candidates that must contain required words (narrows).**

```sparql
SELECT DISTINCT ?s ?o ?sc
WHERE {
  ?s ?p ?o .
  ?o bif:knnSimilar "What is the chasm trap?" OPTION (SCORE ?sc, LIMIT 500) .
  FILTER (CONTAINS(LCASE(STR(?o)), "chasm"))
}
ORDER BY DESC (?sc)
LIMIT 20
```

Add one `CONTAINS` per required word, joined with `&&`. The literal pool applies
before the filter, so raise the inner `LIMIT` if too few rows survive. If the
required words are missing, elicit them first. Name the form used when
reporting results.

### SPARQL vector index — `bif:vector_search`

Use when the user asks for a SPARQL vector index, names one, or wants content known
to be enrolled in one. It returns the enrolled subjects.

```sparql
SELECT ?doc ?score
WHERE {
  ?doc bif:vector_search "reset customer password"
    option (INDEX *, ranking relevance, score ?score, LIMIT 10, ef_search 100) .
}
```

| Scope | `INDEX` option |
|---|---|
| Every active index the caller may read | `INDEX *` (bare, never quoted) |
| One index | `INDEX <{IndexIRI}>`, without `ranking`; add `ORDER BY DESC(?score)`, since rows are not returned sorted |
| Several indexes | `INDEX (<{IndexIRI1}>, <{IndexIRI2}>)`, one parenthesised list |

- **Only enrolled resources are found.** Naming a graph with `FROM` or `GRAPH`
  narrows the results; it does not add a graph to an index. On vec.demo, blog posts
  in no SPARQL vector index returned 0 rows with their graph named, while
  `bif:knnSimilar` ranked them first (2026-12-07).
- **An index IRI is not a graph IRI.** Take it from T10 or the user. An unknown or
  inactive one fails with `VEC53`; omitting `INDEX` when several are active fails
  with `VEC59`.
- **Mixed embedding models:** `ranking raw`, `score_limit` and `distance_limit`
  need indexes that share a model and metric, or they fail with `VEC68`. Use
  `ranking relevance`, the default for `INDEX *`, and keep its row order.
- **Keep `ef_search` at or above `LIMIT`** (`VEC56`).
- **Do not name the score or distance variable `?s`:** it receives the subject.

#### When `bif:knnSimilar` finds content and `bif:vector_search` does not

The two predicates use separate indexes, and the content is in only one of them:

| | `bif:knnSimilar` | `bif:vector_search` |
|---|---|---|
| Index | RDF literal index | SPARQL vector index |
| Holds | String literals in all graphs | Only the resources chosen when it was created |
| A dba sets it up | Once for the server: `DB.DBA.RDF_OBJ_VEC_INDEX_CREATE` | For each selection: `CREATE VECTOR INDEX`, then `REFRESH VECTOR INDEX` |
| New text is searchable | After the literal log is drained or the index refreshed | After a refresh, or a queue drain if created with `maintenance = 'async'` |

On vec.demo (2026-12-07), an RDF literal index covered the blog posts. The six
active SPARQL vector indexes returned only Virtuoso documentation, OpenLink FAQs
and DBpedia.

**What is missing** is a SPARQL vector index that includes the content. Report that,
and use `bif:knnSimilar`, which needs no change on the server. If the user wants
`bif:vector_search`, give them these statements for a dba to run. Never run them
unasked: they change the server.

```sql
SPARQL DEFINE input:storage ""
PREFIX schema: <http://schema.org/>
CREATE VECTOR INDEX <{IndexIRI}>
  KEY ?doc EMBEDDING ?text
  FROM <{G1}>
  FROM <{G2}>
  WHERE { ?doc schema:name ?text }
  USING MODEL '{model}'
  WITH (dimensions = {dimensions}, distance = 'cosine');
```

```sql
SPARQL DEFINE input:storage ""
REFRESH VECTOR INDEX <{IndexIRI}>;
```

A new index is empty until it is refreshed. `{model}` is one registered on the
server, such as `granite-384-local` with 384 dimensions. The `EMBEDDING` variable
decides what can match: this example embeds names only, so a prompt that resembles
an answer's text but not its question will not match. These statements follow the
documentation and have not been run.

Reference: [SPARQL vector index](https://www.openlinksw.com/virtuoso/docs/vector-index/howto-sparql-vector-index/).

### SQL vector index — `X_SIMILAR` and `VECTOR_DISTANCE`

Use for "semantic search" over a relational table. The text column needs a vector
index, and the account needs `SELECT` on the table and read access to the model
registry (the `SPARQL_SELECT` role gives the latter; without it, `SQ033`). Run it
through the SQL routes in `protocol-routing.md`.

```sql
SELECT TOP 10 {key}, {text_column},
       X_SIMILAR ({text_column}, 'reset my password') AS score
  FROM {Catalog.Owner.Table}
 ORDER BY VECTOR_DISTANCE ({text_column}, 'reset my password')
```

- `X_SIMILAR` is a similarity from 0 to 1 (higher is closer); `VECTOR_DISTANCE` is
  a distance (lower is closer).
- **Write the search text into the statement as a literal**, with single quotes
  doubled. Text passed as a bound parameter is not embedded and fails with `VEC33`.
- For better recall, pass k as `X_SIMILAR`'s third argument, well above the row
  count wanted. With neither `TOP` nor k, every row is scored exactly, which is slow
  on a large table.
- **Precomputed vectors:** an index without an embedding model rejects text with
  `VEC88`. Embed the text with the model that produced the stored vectors and pass
  the result: `X_SIMILAR ({vector_column}, DB.DBA.ONNX_EMBED_TEXT_FOR_MODEL ('{model}', '{text}'), 10)`.

The SQL examples here follow the documentation and have not been run against a live
server. Reference:
[SQL vector index](https://www.openlinksw.com/virtuoso/docs/vector-index/howto-sql-vector-index/).

---

## T10 — Vector Index Discovery (on request)

**Trigger:** "List vector indexes", "Find available vector indexes",
"Which vector indexes can I search?"

```sparql
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>

SELECT DISTINCT ?index ?label ?comment
WHERE {
  GRAPH <urn:vvec:indexes> {
    ?index ?p ?o .
    OPTIONAL { ?index rdfs:label ?label }
    OPTIONAL { ?index rdfs:comment ?comment }
  }
}
ORDER BY ?index
```

Run on the requested endpoint (default: the `Vector Search Endpoint`,
`https://vec.demo.openlinksw.com/sparql`; URIBurner has no vector indexes).
For SQL/SPASQL execution,
prefix this query with `SPARQL`. Tabulate all three columns, retaining indexes
whose optional label/comment is absent. Offer the returned `?index` IRIs as
T9 selections. This query lists resources recorded in the index metadata
graph; a row alone does not establish index readiness or its graph mapping.
If no rows are returned, report that no index metadata was **readable** on
that endpoint rather than inventing index IRIs — and do not conclude that the
endpoint lacks vector search. `<urn:vvec:indexes>` is an RDF view over
`DB.DBA.SPARQL_VEC_INDEX`, which ships with no grants for non-DBA readers, so
anonymous callers get nothing (observed on vec.demo.openlinksw.com, where
vector search works). Vector support is decided by VP only. Index IRIs
can also be read from `VEC68` error text, or obtained from the endpoint's
administrator. Run discovery when requested; it is not mandatory before every
vector search.

---

## Example Queries (for `/test_query` validation)

### SPARQL — Persons from DBpedia
```sparql
SELECT DISTINCT ?s
WHERE {
  ?s a schema:Person.
  FILTER (CONTAINS(STR(?s), "dbpedia")).
}
ORDER BY ASC(?s)
LIMIT 10
```

### SPARQL-FED — Spike Lee Films
```sparql
PREFIX dbr: <http://dbpedia.org/resource/>
PREFIX dbo: <http://dbpedia.org/ontology/>
SELECT * WHERE {
  SERVICE <http://dbpedia.org/sparql> {
    SELECT ?movie WHERE {
      ?movie rdf:type dbo:Film ; dbo:director dbr:Spike_Lee .
    } LIMIT 10
  }
}
```

### SPASQL — Spike Lee Films (SQL wrapper)
```sql
SELECT movie
FROM (SPARQL
  PREFIX dbr: <http://dbpedia.org/resource/>
  PREFIX dbo: <http://dbpedia.org/ontology/>
  SELECT ?movie WHERE {
    SERVICE <http://dbpedia.org/sparql> {
      ?movie rdf:type dbo:Film ; dbo:director dbr:Spike_Lee .
    }
  }
) AS movies
```

### SQL — Default
```sql
SELECT TOP 20 * FROM Demo.Demo.Customers
```

### GraphQL — Movies
```graphql
query MyQuery { Movies { iri name description director { name } } }
```
