# Answer-First Editorial Meshup: build kit

The build behind `../answer-first-editorial-meshup-claude_opus_5_5.html` (the Euclid *Dude, Who Moved My Moat?* × VOICE and LOAM collection, published at
https://linkeddata.uriburner.com/DAV/demos/daas/euclid-moats-systems-of-action-voice-loam-meshup-claude_opus_5_5-1.html). `comparison-variant/` holds the
side-by-side form of the same design (Neo4j Document Intelligence × VOICE, published at
https://linkeddata.uriburner.com/DAV/demos/daas/neo4j-document-intelligence-vs-voice-meshup-claude_opus_5_5-1.html).

These are snapshots of working builds, kept so a future collection can start from code instead of a rendered page. Every data list in
`build_ttl.py` is topic-specific and must be replaced; the composition and styles are the reusable part.

## What each file does

| File | Role | Reuse |
|---|---|---|
| `build_ttl.py` | Writes the companion RDF-Turtle. Holds every data list the page renders: `SECTIONS`, `SECTION_STATS`, `THESIS`, `MOATS`, `FLYWHEEL`, `LEDGER`, `GROWTH`, `DIMS`, `FAQ`, `GLOSSARY`, `HOWTO`, `LIVE`, `QUERIES`, `DECK_LINKS`. | Replace all data; keep the `emit`/`lit` helpers, the `cdx:` comparison vocabulary and the acronym pass. |
| `compose.py` | Takes the page `generate_infographic.py` produced, keeps its harness (navigation, HowTo, FAQ, glossary, KG Explorer, SPARQL Workbench, fragment handling, footer, JSON-LD) and replaces the hero and every reading section with editorial markup. Then runs the page-wide passes: first-mention entity links, Query N cross-references, DAV URLs for companion links, acronym expansion, the IRI-in-results gate. | Reusable; section builders read only from `build_ttl.py` data. |
| `ed.css` | Editorial base layer: type scale, hero, cards, comparison matrix, containment diagram, HowTo bands. | Reusable as is. |
| `ed2.css` | This template's visuals: castle-and-moat hero, answer equation, figure cards, weight-shift lanes, scoreboard, context/knowledge split, flywheel, ledger and growth chart, proof cards (code beside results), reading progress. | Reusable; rename topic-specific classes only if the visual changes. |
| `codehl.py` | The shared code component (preferences Step 387). Colours every SPARQL/SQL/SPASQL sample, keeps shown, copied and run text identical, and leaves the generator's own Workbench colouring alone. | Reusable as is. In the original layout it lives at `_build/_shared/codehl.py`; `compose.py` imports it from `HERE.parent / "_shared"`, so put it there or change that line. |
| `build_md.py` | Markdown companion from the same data (synopsis with deck links, figures per section, answer list, tables). | Reusable; adjust section order to the new page. |
| `build_all.sh` | Turtle → generator → Markdown → compose → validators (`validate-kg-compliance.sh`, `validate-harness-contract.py`, `check_acronyms.py`). | Change `STEM`, `SRC`, title, description, tagline and source label. |
| `sparql_run.py` | Runs a saved query anonymously and stores query, rows, timing and run link in `runs/*.json`; the page shows those saved rows. | Reusable. |
| `acronyms.py`, `check_acronyms.py` | First-use acronym expansion and its gate (preferences Step 93). | Extend the acronym table for the new topic. |

Paths are absolute to the original machine (`{LLM_ROOT}/Claude Generated/...`, the skills repository); set them for the new build.

## Page order and what makes it work

1. **Hero**: title, one tagline, a picture of the thesis, four count-up stats. No long paragraphs.
2. **The answer** (`#answer`): the brief answered as an equation of three needs, each naming the part that supplies it and the live queries that show it,
   on a base strip (the headless system of record). Then **the short version**: the abstract with each key example linked to the fragment that shows it
   (`DECK_LINKS`; the build asserts every phrase is in the abstract). The comparison variant replaces the equation with **At a glance**: two lanes, stage by
   stage (source system → VOICE counterpart).
3. **Act I**: the source as figure cards (`SECTION_STATS`: one headline figure taken from the source per section, full text one click away), then a
   directional chart where the source gives only directions (never invent values; say so in the caption).
4. **Act II**: the mechanism (containment: memory ⊃ agent ⊃ skills ⊃ tools, loosely coupled to all four kinds of data space, semantic layer named),
   an interactive diagram with mechanism cards, and the side-by-side matrix (table ≥901px, cards below).
5. **Act III**: evidence from the system's own record (here LOAM's dated output → outcome → rule ledger and rule-growth chart), then live proof cards:
   full width, coloured code beside a three-row result table, long text clamped with the full value in `title`, IRI tails with the full IRI in `title`
   and `href`.
6. **Limits**, then the generator's reference sections (HowTo, FAQ, glossary, KG Explorer, SPARQL Workbench, footer).

Act labels in the eyebrows and a progress bar naming the current act keep the reader oriented across about twenty screens.

## Gates this build passes (rerun them)

- `validate-kg-compliance.sh` 23/23 and `validate-harness-contract.py` PASS; acronyms 0 misses in TTL, HTML and Markdown.
- Code colouring (Step 387): one `.codeblock` per live query with `tk-` spans, shown text equal to the Run link's query, Workbench samples keep the
  generator's `tok-` colouring, one editor layer.
- No broken `#fragment` links; no horizontal overflow at 375 px light and 1280 px dark; no console errors.
- Objectivity grep (comparative-meshup-objectivity.ttl) and the VOICE/LOAM wording rules (Steps 390 and 391).
- After publishing: HEAD each DAV file for its Content-Type (Step 294) and run the companion-graph queries against the loaded graph.
