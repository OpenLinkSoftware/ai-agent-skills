#!/usr/bin/env python3
"""Compose the published page: keep the generator's contract-compliant harness (navigation, HowTo, FAQ, glossary,
KG Explorer, SPARQL Workbench, fragment handling, footer, JSON-LD) and replace the hero and every reading section with
editorial markup (ed.css): the article's argument, where VOICE fits, the head-to-head comparison to spec (Step 183),
live proof and limits, in the standing order. Then run the page-wide passes: entity links, query and weblog links,
publish URLs, acronym expansion and the IRI-in-results gate.
usage: compose.py page.html graph.ttl"""
import html, json, pathlib, re, sys, urllib.parse as up

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_ttl as B  # noqa: E402  (data only)
from acronyms import Expander  # noqa: E402
sys.path.insert(0, str(HERE.parent / "_shared"))
import codehl  # noqa: E402  shared standard code component (preferences Step 387, howto/code-sample-coloring.ttl)

page_path, ttl = sys.argv[1:3]
page = open(page_path, encoding="utf-8").read()
RES = "https://linkeddata.uriburner.com/describe/?url="
enc = lambda s: up.quote(s, safe="")
esc = html.escape
BASE = B.SRC + "#"
D = "http://dbpedia.org/resource/"
DAV = "https://linkeddata.uriburner.com/DAV/demos/daas/"


def kebab(n):
    return re.sub(r"(?<=[a-z0-9])([A-Z])", lambda m: "-" + m.group(1).lower(), n).lower()


def rl(iri):
    return RES + enc(iri)


def A(text, iri, cls=""):
    return '<a%s href="%s" target="_blank" rel="noopener noreferrer">%s</a>' % (' class="%s"' % cls if cls else "", rl(iri), esc(text))


def anchor(fid):
    return '<a class="headline-anchor" href="#%s" aria-label="Copy link to this section">&#182;</a>' % fid


def secid(key):
    return kebab(key[3:]) if key.startswith("sec") else kebab(key)


def xref_text(t):
    t = esc(t)
    return re.sub(r"\b(Query|Queries)\s+((?:(?:1[01]|[1-9])(?:,\s*|\s+to\s+|\s+and\s+)?)+)",
                  lambda m: m.group(1) + " " + re.sub(r"\b(1[01]|[1-9])\b", lambda x: '<a class="xref" href="#query-%s">%s</a>' % (x.group(1), x.group(1)), m.group(2)), t)


MESH = {k: (t, a, parts) for k, t, a, parts in B.MESH}

# ── Hero ──────────────────────────────────────────────────────────────────────
abstract = re.sub(r"</?p>", "", re.search(r'schema:abstract \\"\\"\\"(.*?)\\"\\"\\"@en', open(B.__file__).read(), re.S).group(1))
sents = re.split(r"(?<=\.)\s+(?=[A-Z])", abstract)
lede, rest = " ".join(sents[:2]), " ".join(sents[2:])
HERO_VIZ = (
    '<svg viewBox="0 0 960 236" role="img" aria-label="Neo4j Document Intelligence and VOICE, read side by side">'
    '<defs><linearGradient id="edArc" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fbbf24"/><stop offset="1" stop-color="#00b4ff"/></linearGradient></defs>'
    '<path class="hv-arc" d="M150,128 C 350,20 610,20 810,128"/>'
    + "".join('<circle class="hv-run" r="5"><animateMotion dur="3.4s" begin="%ss" repeatCount="indefinite" path="M150,128 C 350,20 610,20 810,128"/></circle>' % b for b in ("0", "1.15", "2.3"))
    + '<text class="hv-tag" x="480" y="86" text-anchor="middle">DOCUMENTS &#8594; ENTITIES &#183; RELATIONSHIPS &#183; SOURCES</text>'
    '<a href="%s" target="_blank" rel="noopener noreferrer"><g><rect class="hv-box" x="30" y="128" width="240" height="72" rx="16"/>'
    '<circle class="hv-dot-l" cx="70" cy="164" r="16"/><text class="hv-name" x="98" y="160">Document Intelligence</text>'
    '<text class="hv-sub" x="98" y="180">MODEL &#183; IMPORT &#183; RESOLVE</text></g></a>' % rl(BASE + "termDocumentIntelligence")
    + '<a href="%s" target="_blank" rel="noopener noreferrer"><g><rect class="hv-box" x="690" y="128" width="240" height="72" rx="16"/>'
    '<circle class="hv-dot-r" cx="730" cy="164" r="16"/><text class="hv-name" x="758" y="160">VOICE</text>'
    '<text class="hv-sub" x="758" y="180">MEMORY &#183; AGENTS &#183; DATA</text></g></a>' % rl(B.VOICE)
    + '<g class="hv-chip"><rect x="92" y="208" width="116" height="22" rx="11"/><text x="150" y="223" text-anchor="middle">NEO4J AURADB</text></g>'
    '<g class="hv-chip"><rect x="736" y="208" width="148" height="22" rx="11"/><text x="810" y="223" text-anchor="middle">OPENLINK ENGINE</text></g>'
    '</svg>')
byline = ", ".join(A(n, BASE + k) for k, n in B.AUTHORS[:-1]) + " and " + A(B.AUTHORS[-1][1], BASE + B.AUTHORS[-1][0])
hero = (
    '<section class="ed-hero hero" id="hero"><div class="ed-hero-inner">'
    '<div class="ed-hero-eyebrow">Knowledge graph (KG) meshup &#183; Neo4j blog &#183; 3 December 2026</div>'
    '<h1>Neo4j Document Intelligence, <span class="accent-word">Read Against VOICE</span></h1>'
    '<p class="ed-hero-tag">Documents in, a knowledge graph out: each stage of Neo4j&#8217;s pipeline set beside VOICE, with the VOICE side shown by queries you can run.</p>'
    '<div class="ed-stats">'
    '<div class="ed-stat"><b data-count="12">12</b><span><a href="#comparison">dimensions compared</a></span></div>'
    '<div class="ed-stat"><b data-count="10">10</b><span><a href="#query-1">document graphs queried together</a></span></div>'
    '<div class="ed-stat"><b data-count="7">7</b><span><a href="#live">live queries, one of them vector search</a></span></div>'
    '<div class="ed-stat"><b data-count="35">35</b><span><a href="#query-5">PDF figures, described</a></span></div>'
    '</div>'
    '<div class="ed-hero-viz">%s</div>'
    '<div class="ed-hero-meta"><span>Post by %s</span><span><a href="%s" target="_blank" rel="noopener noreferrer">Document Intelligence is now generally available &#8599;</a></span></div>'
    '<div class="ed-hero-meta"><span>KG curated by <a href="https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/kg-generator" target="_blank" rel="noopener noreferrer">kg-generator</a>, '
    '<a href="https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/rdf-infographic-skill" target="_blank" rel="noopener noreferrer">rdf-infographic-skill</a> and '
    '<a href="https://www.anthropic.com/claude" target="_blank" rel="noopener noreferrer">Claude Opus 5.5</a> on behalf of %s</span></div>'
    '</div></section>'
    % (HERO_VIZ, byline, B.SRC, A("Kingsley Uyi Idehen", B.KS)))

def deck(text):
    out = esc(text)
    for phrase, frag in B.DECK_LINKS:
        e = esc(phrase)
        if e in out:
            out = out.replace(e, '<a class="deck-link" href="#%s">%s</a>' % (frag, e), 1)
    return out


_missing = [p for p, f in B.DECK_LINKS if p not in abstract]
assert not _missing, "deck phrases not in the abstract: %s" % _missing
lanes = "".join('<div class="gl-row" id="%s"><span class="gl-n">%d</span><span class="gl-from">%s</span><span class="gl-arrow" aria-hidden="true">&#8594;</span><span class="gl-to">%s</span></div>'
                % (kebab(k), j, A(n, BASE + k), esc(d)) for j, (k, n, d) in enumerate(B.PIPELINE_MAP, 1))
glance = ('<section class="ed-section" id="glance"><div class="ed-eyebrow">At a glance</div>'
          '<h2>%s%s</h2>'
          '<p class="ed-sub">Each stage of the Document Intelligence pipeline, beside what VOICE does at the same stage. The relation and the evidence for each are in the side-by-side comparison below.</p>'
          '<div class="gl" id="piece-map"><div class="gl-head"><span></span><h4 class="gl-h l">Neo4j Document Intelligence</h4><span></span><h4 class="gl-h r">VOICE</h4></div>%s</div>'
          '<div class="ans-short" id="short-version"><h3>The short version%s</h3><p class="lede">%s</p><p>%s</p></div></section>'
          % (A("The post's pipeline and its VOICE counterparts", BASE + "pipelineMap"), anchor("glance"), lanes, anchor("short-version"), deck(lede), deck(rest)))

# ── The article's argument ───────────────────────────────────────────────────
cards = []
for i, (key, title, abstract_s, parts) in enumerate(B.SECTIONS, 1):
    sid = secid(key)
    pts = "".join('<li id="%s"><strong>%s</strong>%s</li>' % (kebab(pk), A(pt, BASE + pk), esc(pd)) for pk, pt, pd in parts)
    fig, note = B.SECTION_STATS[key]
    cards.append('<article class="ac-card" id="%s"><div class="ed-index">%02d &#183; the post</div><div class="ac-fig">%s</div><p class="ac-note">%s</p>'
                 '<h3>%s%s</h3><details class="ac-more"><summary>Read the section</summary><p>%s</p>%s</details></article>'
                 % (sid, i, esc(fig), esc(note), A(title, BASE + key), anchor(sid), esc(abstract_s), ('<ul class="ed-points">%s</ul>' % pts) if pts else ""))
article = ('<section class="ed-section" id="article"><div class="ed-eyebrow">Act I &#183; The post</div>'
           '<h2>What the Neo4j post describes%s</h2>'
           '<p class="ed-sub serif">Document Intelligence in seven parts, each with the figure that carries it.</p>'
           '<div class="ac-grid">%s</div></section>' % (anchor("article"), "".join(cards)))

# ── Where VOICE fits (Memory > Agent > Skills > Tools, loosely coupled to data spaces) ──
vt, va, vparts = MESH["secVoice"]
role = {"vLoam": ("mem", "Memory"), "vAgent": ("agent", "Agent surface"), "vSkills": ("skill", "Skills"), "vData": ("data", "Data spaces")}
contain = (
    '<div class="ed-contain" role="img" aria-label="VOICE: memory contains the agent, the agent comprises skills, skills comprise tools; data spaces sit outside, loosely coupled">'
    '<p class="ed-contain-cap">How VOICE is composed</p>'
    '<div class="ed-box mem"><span class="ed-box-label">%s &#183; memory</span>'
    '<div class="ed-box agent"><span class="ed-box-label">%s &#183; agent surface</span>'
    '<div class="ed-box skill"><span class="ed-box-label">%s &#183; skills</span>'
    '<div class="ed-box tool">tools: SQL &#183; SPARQL &#183; SPASQL &#183; HTTP &#183; MCP</div></div></div></div>'
    '<div class="ed-couple">loosely coupled to</div>'
    '<div class="ed-box data"><span class="ed-box-label">Data spaces</span><p class="ds-layer">Semantic layer: ontologies (schema.org and domain terms)</p><p>Over loosely coupled databases, knowledge bases, filesystems (such as the WebDAV folders the PDFs sit in) and APIs, reached in place.</p></div>'
    '</div>' % (A("LOAM", B.LOAM), A("OPAL", BASE + "opal"), A("OpenLink Agent Skills", BASE + "openlinkAgentSkills")))
mcards = "".join('<div class="ed-mcard %s" id="%s"><span class="ed-role">%s</span><h3>%s%s</h3><p>%s</p></div>'
                 % (role[pk][0], kebab(pk), role[pk][1], A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in vparts)
maprows = "".join('<div class="ed-map-row" id="%s"><span class="from">%s</span><span class="arrow" aria-hidden="true">&#8594;</span><span class="to">%s</span></div>'
                  % (kebab(k), A(n, BASE + k), esc(d)) for k, n, d in B.PIPELINE_MAP)
st, sa, sparts = MESH["secRoutes"]
stiles = "".join('<div class="ed-tile" id="%s"><h4>%s%s</h4><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in sparts)
voice = ('<section class="ed-section" id="voice"><div class="ed-eyebrow">Act II &#183; The VOICE side</div>'
         '<h2>%s%s</h2><p class="ed-sub">%s</p>'
         '<div class="ed-voice-grid">%s<div class="ed-mesh">%s</div></div>'
         '<div class="ed-sub-block" id="routes"><h3>%s%s</h3><p class="ed-sub">%s</p><div class="ed-cards4">%s</div></div>'
         '</section>' % (A(vt, BASE + "secVoice"), anchor("voice"), esc(va), contain, mcards,
                         A(st, BASE + "secRoutes"), anchor("routes"), esc(sa), stiles))

# ── A sample of demos from the URIBurner weblog ─────────────────────────────
_lib = {r["graph"]["value"]: r for r in json.load(open(B.RUNS / "q1-library.json"))["result"]["rows"]}
_trip = {r["g"]["value"]: r["triples"]["value"] for r in json.load(open(B.RUNS / "probe.json"))["result"]["rows"]}
dt, da, _ = MESH["secDemos"]
dcards = []
for k, stem, title, kind, srcurl, gpath in B.DEMOS:
    g = B.DAVD + gpath
    row = _lib.get(g)
    stats = ('<span>%s triples</span><span>%s entities</span><span>%s questions</span><span>%s terms</span>'
             % ("{:,}".format(int(_trip[g])), row["entities"]["value"], row["questions"]["value"], row["terms"]["value"])) if row else ""
    src = (' &#183; <a href="%s" target="_blank" rel="noopener noreferrer">source &#8599;</a>' % esc(srcurl)) if srcurl else ""
    dcards.append('<article class="ed-demo" id="%s"><span class="ed-demo-kind">%s</span><h3><a href="%s%s.html" target="_blank" rel="noopener noreferrer">%s</a>%s</h3>'
                  '<p class="ed-demo-stats">%s</p><p class="ed-demo-graph">Named graph: <a href="%s" target="_blank" rel="noopener noreferrer">%s</a>%s</p></article>'
                  % (kebab(k), esc(kind), B.WEBLOG, stem, esc(title), anchor(kebab(k)), stats, rl(g), esc(gpath), src))
pdfcards = []
for pdf, head, pub in [(B.PDF_NV, "Letting Models Manage Their Own Context: Where We Stand", "NVIDIA technical report"),
                       (B.PDF_TR, "The New Trust Architecture for AI", "DigiCert whitepaper")]:
    row = _lib[pdf]
    pdfcards.append('<article class="ed-demo pdf" id="%s"><span class="ed-demo-kind">PDF &#183; OPAL batch mode &#183; %s</span><h3>%s</h3>'
                    '<p class="ed-demo-stats"><span>%s entities</span><span>%s questions</span><span>%s terms</span><span>%s how-to steps</span></p>'
                    '<p class="ed-demo-graph"><a href="%s" target="_blank" rel="noopener noreferrer">PDF &#8599;</a> &#183; named graph is the same URL</p></article>'
                    % ("pdf-" + kebab(pdf.rsplit("/", 1)[1].split(".")[0])[:40], esc(pub), A(head, pdf + "#article"),
                       row["entities"]["value"], row["questions"]["value"], row["terms"]["value"], row["steps"]["value"], esc(pdf)))
demos = ('<section class="ed-section" id="demos"><div class="ed-eyebrow">Act II &#183; The library</div><h2>%s%s</h2><p class="ed-sub">%s</p>'
         '<h3 class="qh" id="pdf-graphs">Two PDFs, through OPAL batch mode%s</h3><div class="ed-demos">%s</div>'
         '<h3 class="qh" id="weblog-demos">Eight weblog collections, from eight kinds of source%s</h3><div class="ed-demos">%s</div></section>'
         % (A(dt, BASE + "secDemos"), anchor("demos"), esc(da), anchor("pdf-graphs"), "".join(pdfcards), anchor("weblog-demos"), "".join(dcards)))

# ── Comparison: dual presentation to spec ────────────────────────────────────
def relcls(rel):
    return "one" if rel.startswith("addressed") else "diff" if rel.startswith("different") or rel.startswith("open choice") else "same"


CITES = {"dimSources": [(B.POST_BLW, "Beyond LLM Wiki")], "dimScale": [(B.POST_BLW, "Beyond LLM Wiki")]}


def evidence(k, tier):
    chips = ['<a class="ev-cite" href="%s" target="_blank" rel="noopener noreferrer">Neo4j post</a>' % rl(BASE + "sourceArticle")]
    chips += ['<a class="ev-cite" href="%s" target="_blank" rel="noopener noreferrer">%s</a>' % (esc(u), esc(n)) for u, n in CITES.get(k, [])]
    return '<div class="ev"><span class="ev-label">Evidence</span><span>%s</span><span class="ev-cites">%s</span></div>' % (xref_text(tier), "".join(chips))


ENT = [("factory", "Neo4j Document Intelligence", BASE + "termDocumentIntelligence", "Neo4j AuraDB"), ("voice", "VOICE", B.VOICE, "OpenLink context engine")]
rows = []
for k, name, desc, rel, tier, a, v, qs in B.DIMS:
    did = kebab(k)
    rows.append('<tr class="dim-row" id="%s"><th scope="row"><span class="dim-name">%s%s</span><span class="ed-rel %s">%s</span><span class="dim-desc">%s</span></th>'
                '<td class="ent-factory"><span class="pos-stance">%s</span><span class="pos-text">%s</span></td>'
                '<td class="ent-voice"><span class="pos-stance">%s</span><span class="pos-text">%s</span></td></tr>'
                '<tr class="ev-row"><td colspan="3">%s</td></tr>'
                % (did, A(name, BASE + k), anchor(did), relcls(rel), esc(rel), esc(desc), esc(a[0]), esc(a[1]), esc(v[0]), esc(v[1]), evidence(k, tier)))
thead = ('<thead><tr><th scope="col">Dimension</th>' + "".join(
    '<th scope="col" class="ent-%s"><span class="ent-name">%s</span><span class="ent-badge">%s</span></th>' % (c, A(n, iri), esc(b)) for c, n, iri, b in ENT) + "</tr></thead>")
table = ('<div class="comparison-table-view" role="region" aria-label="Comparison matrix for larger screens">'
         '<table class="comparison-table"><colgroup><col class="c-dim"><col class="c-ent"><col class="c-ent"></colgroup>%s<tbody>%s</tbody></table></div>' % (thead, "".join(rows)))
ccards = []
for c, n, iri, b in ENT:
    body = []
    for k, name, desc, rel, tier, a, v, qs in B.DIMS:
        pos = a if c == "factory" else v
        body.append('<div class="comp-row" data-dim="%s"><div class="comp-row-label">%s<span class="ed-rel %s">%s</span></div>'
                    '<div class="comp-row-value"><span class="pos-stance">%s</span><span class="pos-text">%s</span>%s</div></div>'
                    % (kebab(k), A(name, BASE + k), relcls(rel), esc(rel), esc(pos[0]), esc(pos[1]), evidence(k, tier)))
    ccards.append('<article class="comp-card ent-%s"><div class="comp-card-header"><span class="ent-name">%s</span><span class="ent-badge">%s</span></div>'
                  '<div class="comp-card-body">%s</div></article>' % (c, A(n, iri), esc(b), "".join(body)))
cards_view = ('<div class="comparison-cards-view" role="region" aria-label="Comparison cards for smaller screens">'
              '<p class="ed-view-hint">Each card lists all twelve dimensions for one side.</p><div class="comparison-cards">%s</div></div>' % "".join(ccards))
comparison = ('<section class="ed-section" id="comparison"><div class="ed-eyebrow" id="dimensions">Act II &#183; Side by side</div>'
              '<h2>%s%s</h2>'
              '<p class="ed-sub">Twelve dimensions. Each row states what the Neo4j post describes and what VOICE documents or demonstrates, how the two relate, and the evidence behind it.</p>'
              '<div class="ed-legend"><span class="ed-rel same">shared ground</span><span class="ed-rel diff">different approach</span><span class="ed-rel one">one side only</span></div>'
              '<div class="comparison-wrap" data-comparison-layout="responsive">%s%s</div></section>'
              % (A("Document Intelligence and VOICE, side by side", BASE + "secDimensions"), anchor("comparison"), table, cards_view))

# ── Live proof ────────────────────────────────────────────────────────────────
def cell_link(v, graph):
    if graph == "vec":  # endpoint-matched /describe (Step 380): Query 7 hits were served by vec.demo
        href = "https://vec.demo.openlinksw.com/describe/?url=" + enc(v)
    elif v.startswith("http://demo.openlinksw.com/") or v.startswith("https://demo.openlinksw.com/"):
        href = "https://demo.openlinksw.com/describe/?uri=" + enc(v) + ("&graph=" + enc(graph) if graph else "")
    else:
        href = RES + enc(v)
    short = "/".join(re.sub(r"^https?://[^/]+/?", "", v).rstrip("/").split("/")[-2:]) or v  # compact tail; full IRI in title and href
    return '<a class="iri" href="%s" title="%s" target="_blank" rel="noopener noreferrer">%s</a>' % (esc(href), esc(v), esc(short))


def fmt_num(v):
    try:
        f = float(v)
        return "{:,}".format(int(f)) if f == int(f) else v
    except ValueError:
        return None


def result_table(lang, runfile, graph, limit=5):
    d = json.load(open(B.RUNS / runfile))
    if lang == "SPARQL":
        vars_, rws = d["result"]["vars"], d["result"]["rows"]
        get = lambda r, v: (r.get(v, {}).get("value", ""), r.get(v, {}).get("type", "literal"))
    else:
        vars_, rws = d["vars"], d["rows"]
        get = lambda r, v: (r.get(v, ""), "uri" if r.get(v, "").startswith("http") else "literal")
    head = "".join('<th scope="col">%s</th>' % esc(v) for v in vars_)
    body = []
    for r in rws[:limit]:
        tds = []
        for v in vars_:
            val, typ = get(r, v)
            if typ == "uri":
                tds.append("<td>%s</td>" % cell_link(val, graph))
            else:
                nn = fmt_num(val)
                tds.append('<td class="num">%s</td>' % nn if nn is not None else ("<td><span class=\"clip\" title=\"%s\">%s</span></td>" % (esc(val), esc(val)) if len(val) > 80 else "<td>%s</td>" % esc(val)))
        body.append("<tr>%s</tr>" % "".join(tds))
    more = ('<p class="kf-more">Showing %d of %d rows.</p>' % (min(limit, len(rws)), len(rws))) if len(rws) > limit else ""
    return ('<div class="kf-table-wrap"><table class="kf-result"><thead><tr>%s</tr></thead><tbody>%s</tbody></table></div>%s' % (head, "".join(body), more)), len(rws)


GRAPHS = {q[0]: ("vec" if q[0] == "q7" else "") for q in B.LIVE}
qcards = []
for i, (k, lang, name, desc, runfile, sqlname, appex) in enumerate(B.LIVE, 1):
    text, rws, ms, run, app = B.run_info(k, lang, runfile, sqlname, appex)
    graph = GRAPHS[k] or (json.load(open(B.RUNS / runfile)).get("graph", "") if lang == "SPARQL" else "")
    tbl, n = result_table(lang, runfile, graph, limit=3)
    if lang != "SQL":  # IRI-in-solution gate (howto/sparql-example-query-iri-in-solution.ttl)
        assert "describe/?" in tbl, "Query %d (%s) returns no IRI in its results" % (i, lang)
    links = ['<a class="kf-run" href="%s" target="_blank" rel="noopener noreferrer">&#9654; %s</a>' % (esc(run), "Run on the vec.demo SPARQL endpoint" if k == "q7" else "Run on the URIBurner SPARQL endpoint")]
    if app:
        links.append('<a class="kf-app" href="%s" target="_blank" rel="noopener noreferrer">Open in the Virtuoso Data Spaces app</a>' % esc(app))
    code = codehl.render(text, lang, "Runs on %s, no sign-in" % ("vec.demo.openlinksw.com" if k == "q7" else "URIBurner"), run)
    extra = ('<p class="kf-links">%s</p>' % " ".join(links[1:])) if len(links) > 1 else ""
    qcards.append('<article class="kf-live" id="query-%d"><div class="kf-head"><span class="qcard-title">%s%s</span><span class="lang-badge lang-%s">%s</span></div>'
                  '<div class="sparql-body"><p class="kf-desc">%s</p>%s'
                  '<p class="kf-rows">Returned %d rows on %s%s.</p>%s%s</div></article>'
                  % (i, A("Query %d: %s" % (i, name), BASE + k), anchor("query-%d" % i), lang.lower(), lang, esc(desc), code, n,
                     B.run_date(k)[0], (" in %s ms" % "{:,}".format(ms)) if ms else "", tbl, extra))
lt, la, lparts = MESH["secLive"]
findings = "".join('<div class="ed-finding" id="%s"><h3>%s%s</h3><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), xref_text(pd)) for pk, pt, pd in lparts)
signin = ('<p class="signin-note"><strong>No sign-in needed:</strong> Queries 1 to 6 run on the public URIBurner SPARQL endpoint and Query 7 on vec.demo.openlinksw.com. '
          'Every IRI in the results opens its description page.</p>')
live = ('<section class="ed-section" id="live"><div class="ed-eyebrow">Act III &#183; Proof that runs</div><h2>%s%s</h2><p class="ed-sub">%s</p>'
        '<div class="ed-findings">%s</div><h3 class="qh" id="live-queries">Seven SPARQL queries: ten document graphs and a vector search%s</h3>%s<div class="kf-grid">%s</div></section>'
        % (A("Ten documents, ten named graphs, queried live on URIBurner", BASE + "secLive"), anchor("live"), esc(la), findings, anchor("live-queries"), signin, "".join(qcards)))

nt, na, nparts = MESH["secNotBuilt"]
limits = "".join('<div class="ed-limit" id="%s"><h3>%s%s</h3><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in nparts)
notbuilt = ('<section class="ed-section" id="not-built"><div class="ed-eyebrow">Limits</div><h2>%s%s</h2><p class="ed-sub">%s</p><div class="ed-limits">%s</div></section>'
            % (A(nt, BASE + "secNotBuilt"), anchor("not-built"), esc(na), limits))

# ── HowTo layered pipeline (three bands) ─────────────────────────────────────
SHORT = ["Store in WebDAV", "OPAL batch mode", "Or a skill per source", "One graph per doc", "Shared IRIs", "Validate", "Query across", "Expose to agents"]
LAYER = ["data"] * 3 + ["know"] * 3 + ["mem"] * 2
POS = [(150, 92), (480, 92), (810, 92), (150, 248), (480, 248), (810, 248), (320, 404), (640, 404)]


def hz_node(i):
    x, y = POS[i]
    return ('<a href="%s" target="_blank" rel="noopener noreferrer"><g class="hz-node %s"><circle cx="%d" cy="%d" r="21"/>'
            '<text class="hz-num" x="%d" y="%d">%d</text><text class="hz-text" x="%d" y="%d">%s</text></g></a>'
            % (rl(BASE + "hs%d" % (i + 1)), LAYER[i], x, y, x, y + 5, i + 1, x, y + 40, esc(SHORT[i])))


howto_viz = ('<div class="ed-howto-viz"><svg viewBox="0 0 960 470" role="img" aria-label="The eight steps in three layers: documents, graphs, access">'
             '<rect class="hz-band data" x="16" y="14" width="928" height="132" rx="16"/><text class="hz-label data" x="38" y="40">DOCUMENTS</text><text class="hz-sub" x="38" y="56">files in place &#183; batch mode &#183; skills</text>'
             '<rect class="hz-band know" x="16" y="170" width="928" height="132" rx="16"/><text class="hz-label know" x="38" y="196">GRAPHS</text><text class="hz-sub" x="38" y="212">named graphs &#183; shared identifiers &#183; validation</text>'
             '<rect class="hz-band mem" x="16" y="326" width="928" height="132" rx="16"/><text class="hz-label mem" x="38" y="352">ACCESS</text><text class="hz-sub" x="38" y="368">SPARQL &#183; SQL &#183; MCP &#183; OpenAPI &#183; A2A</text>'
             '<path class="hz-flow" d="M150,92 H810 M810,92 C810,170 150,170 150,248 M150,248 H810 M810,248 C810,326 320,326 320,404 M320,404 H640"/>'
             + "".join(hz_node(i) for i in range(8)) + '</svg></div>')

# ── Splice: replace hero and reading sections, reorder, insert HowTo diagram ───
def cut(pg, sid):
    m = re.search(r'<section\b[^>]*\bid="%s"[^>]*>' % re.escape(sid), pg)
    assert m, "section " + sid
    end = pg.index("</section>", m.end()) + len("</section>")
    return pg[:m.start()] + pg[end:], m.start()


for _key in ["synopsis", "comparison"] + [secid(x[0]) for x in B.SECTIONS] + [secid(x[0]) for x in B.MESH]:
    if re.search(r'<section\b[^>]*\bid="%s"' % re.escape(_key), page):
        page, _ = cut(page, _key)
page, hpos = cut(page, "hero")
page = page[:hpos] + hero + glance + article + voice + demos + comparison + live + notbuilt + page[hpos:]
m = re.search(r'(<section\b[^>]*\bid="howto"[^>]*>.*?</div>)', page, re.S)  # after the section head block
assert m
page = page[:m.end()] + howto_viz + page[m.end():]

# navigation in the new order
NAV = [("hero", "Overview"), ("glance", "At a glance"), ("article", "What the post describes"), ("voice", "Where VOICE fits"), ("demos", "The library"), ("comparison", "Side by side"),
       ("live", "Proof that runs"), ("not-built", "Limits"), ("howto", "How-To"), ("faq", "FAQ"), ("glossary", "Glossary"),
       ("kg-explorer", "Knowledge Graph Explorer"), ("sparql-explorer", "SPARQL Workbench")]
navhtml = "".join('<a href="#%s" class="section-link">%s</a>' % (i, esc(t)) for i, t in NAV)
page = re.sub(r'(<div id="nav-links">).*?(</div>)', lambda mm: mm.group(1) + navhtml + mm.group(2), page, count=1, flags=re.S)

# ── Page-wide passes ──────────────────────────────────────────────────────────
ENTITIES = [
    ("Neo4j", D + "Neo4j"), ("AuraDB", D + "Neo4j"), ("Document Intelligence", BASE + "termDocumentIntelligence"), ("graph model", BASE + "termGraphModel"),
    ("managed import", BASE + "termManagedImport"), ("Entity resolution", BASE + "termEntityResolution"), ("entity resolution", BASE + "termEntityResolution"),
    ("chunks", BASE + "termChunk"), ("embedding", D + "Word_embedding"), ("GraphRAG", D + "Retrieval-augmented_generation"),
    ("Aura API", BASE + "auraApi"), ("Amazon S3", D + "Amazon_S3"), ("Google Cloud Storage", D + "Google_Cloud_Storage"), ("Azure Blob Storage", D + "Microsoft_Azure"),
    ("Microsoft Word", D + "Microsoft_Word"), ("PDF", D + "PDF"), ("Model Context Protocol", D + "Model_Context_Protocol"),
    ("VOICE", B.VOICE), ("LOAM", B.LOAM), ("OPAL batch mode", BASE + "termOpalBatchMode"), ("OPAL", BASE + "opal"), ("Virtuoso", D + "Virtuoso_Universal_Server"),
    ("OpenLink Agent Skills", BASE + "openlinkAgentSkills"), ("kg-generator", B.KGG), ("Beyond LLM Wiki", BASE + "termBeyondLlmWiki"), ("semantic layer", BASE + "termSemanticLayer"), ("URIBurner weblog", "https://linkeddata.uriburner.com/weblog/"),
    ("named graph", BASE + "termNamedGraph"), ("vector similarity search", BASE + "termVectorSearch"), ("bif:vector_search", BASE + "termVectorSearch"), ("SPASQL", BASE + "termSpasql"), ("SPARQL", D + "SPARQL"), ("schema.org", D + "Schema.org"),
    ("WebDAV", D + "WebDAV"), ("NVIDIA", D + "Nvidia"), ("DigiCert", D + "DigiCert"), ("knowledge graph", D + "Knowledge_graph"),
    ("large language model", D + "Large_language_model"), ("RDF", D + "Resource_Description_Framework"), ("hyperlink", BASE + "termHyperlinkId"),
    ("attribute-based access control", BASE + "termAbac"),
]
ENTITIES.sort(key=lambda e: -len(e[0]))
iri_of = dict(ENTITIES)
ent_re = re.compile(r"(?<![\w/.:-])(" + "|".join(re.escape(n) for n, _ in ENTITIES) + r")(?![\w-])")
SKIP_TAGS = {"a", "pre", "code", "h1", "h2", "h3", "h4", "summary", "script", "style", "button", "textarea", "select", "option", "label", "th", "td",
             "figcaption", "cite", "table", "svg"}
SKIP_SECTIONS = {"hero", "kg-explorer", "sparql-explorer", "footer"}


def walk(seg, skip, fn):
    out, stack = [], []
    for tok in re.split(r"(<[^>]+>)", seg):
        if tok.startswith("<"):
            mm = re.match(r"<(/?)([a-zA-Z0-9]+)", tok)
            if mm and mm.group(2).lower() in skip and not tok.endswith("/>"):
                if mm.group(1):
                    while stack and stack[-1] != mm.group(2).lower():
                        stack.pop()
                    if stack:
                        stack.pop()
                else:
                    stack.append(mm.group(2).lower())
            out.append(tok)
        elif stack or not tok.strip():
            out.append(tok)
        else:
            out.append(fn(tok))
    return "".join(out)


def link_section(seg):
    seen = set()

    def rep(mm):
        iri = iri_of[mm.group(1)]
        if iri in seen:
            return mm.group(0)
        seen.add(iri)
        return '<a class="entity-link" target="_blank" rel="noopener noreferrer" href="%s%s">%s</a>' % (RES, enc(iri), mm.group(0))
    return walk(seg, SKIP_TAGS, lambda t: ent_re.sub(rep, t))


def xref_queries(seg):
    return walk(seg, {"a", "pre", "code", "script", "style", "summary", "h1", "h2", "h3", "svg", "textarea"},
                lambda t: re.sub(r"\b(Query|Queries)\s+((?:(?:1[01]|[1-9])(?:,\s*|\s+to\s+|\s+and\s+)?)+)",
                                 lambda m: m.group(1) + " " + re.sub(r"\b(1[01]|[1-9])\b", lambda x: '<a class="xref" href="#query-%s">%s</a>' % (x.group(1), x.group(1)), m.group(2)), t))


parts = re.split(r"(<section\b[^>]*>)", page)
for k in range(1, len(parts), 2):
    sid = re.search(r'id="([^"]+)"', parts[k])
    if (sid and sid.group(1) in SKIP_SECTIONS) or 'class="hero' in parts[k] or 'ed-hero' in parts[k]:
        continue
    body, sep, rest = parts[k + 1].partition("</section>")
    parts[k + 1] = xref_queries(link_section(body)) + sep + rest
page = "".join(parts)

POST_LINKS = [("Scaling the LLM Wiki", B.POST_SLW)]
page = walk(page, {"a", "script", "style", "pre", "code", "title", "head", "h1", "h2", "h3", "h4", "summary", "nav", "th", "button", "label", "option", "textarea", "svg"},
            lambda t: [t := t.replace(nm, '<a class="post-link" href="%s" target="_blank" rel="noopener noreferrer">%s</a>' % (esc(u), nm)) for nm, u in POST_LINKS][-1])

# published edition: no filesystem-relative links (dav-public-url-default.ttl); the Markdown is never uploaded (Step 259)
page = page.replace("../rdf/%s.ttl" % B.STEM, DAV + B.STEM + ".ttl").replace('href="%s.html"' % B.STEM, 'href="%s%s.html"' % (DAV, B.STEM))
rel = [h for h in re.findall(r'href="([^"]*)"', page) if not re.match(r"(https?://|#)", h)]
assert not rel, "relative hrefs remain: %s" % rel[:5]

# Step 93: expand each acronym at its first prose use (headings, code, labels, nav, svg and scripts excluded)
ex = Expander()
page = walk(page, {"script", "style", "pre", "code", "title", "head", "h1", "h2", "h3", "h4", "h5", "h6", "summary", "nav", "button", "label", "option",
                   "select", "th", "textarea", "svg"}, lambda t: html.escape(ex.text(html.unescape(t)), quote=False))

# ── Head and behaviour ────────────────────────────────────────────────────────
fonts = ('<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'
         '<link href="https://fonts.googleapis.com/css2?family=Space+Grotesk:wght@500;600;700&family=Inter:wght@400;500;600&family=Newsreader:ital,opsz,wght@0,6..72,400;1,6..72,400&family=JetBrains+Mono:wght@400;600;700&display=swap" rel="stylesheet">')
css = open(HERE / "ed.css", encoding="utf-8").read() + "\n" + codehl.CSS
script = """<script id="ed-behaviour">
(function(){
  function visible(el){return !!(el && el.offsetParent !== null);}
  function go(){
    var h = decodeURIComponent(location.hash.slice(1)); if(!h) return;
    var el = document.getElementById(h);
    if(el && !visible(el) && el.matches && el.matches('tr.dim-row')){   /* comparison row hidden at phone width: use its card row */
      var alt = document.querySelector('.comp-row[data-dim="' + h + '"]'); if(alt) el = alt;
    }
    if(!el) return;
    for(var n = el; n; n = n.parentElement){ if(n.tagName === 'DETAILS') n.open = true; }
    el.scrollIntoView({block:'start'});
  }
  window.addEventListener('hashchange', go); document.addEventListener('DOMContentLoaded', go);
  document.addEventListener('DOMContentLoaded', function(){
    var bar = document.createElement('div'); bar.className = 'read-progress'; bar.setAttribute('aria-hidden', 'true');
    bar.innerHTML = '<span class="rp-fill"></span><span class="rp-act"></span>'; document.body.appendChild(bar);
    var fill = bar.firstChild, act = bar.lastChild;
    var marks = [['glance','At a glance'],['article','Act I · The post'],['voice','Act II · VOICE beside it'],['live','Act III · Proof'],['not-built','Limits'],['howto','Reference']]
      .map(function(m){ return [document.getElementById(m[0]), m[1]]; }).filter(function(m){ return m[0]; });
    function upd(){
      var h = document.documentElement, p = h.scrollTop / Math.max(1, h.scrollHeight - h.clientHeight);
      fill.style.width = (p * 100).toFixed(1) + '%'; var cur = '';
      marks.forEach(function(m){ if(m[0].getBoundingClientRect().top < 140) cur = m[1]; });
      act.textContent = cur; bar.classList.toggle('show', !!cur);
    }
    window.addEventListener('scroll', upd, {passive:true}); upd();
    if(!window.matchMedia('(prefers-reduced-motion: reduce)').matches){
      document.querySelectorAll('.ed-stat b[data-count]').forEach(function(b){
        var end = +b.getAttribute('data-count'), t0 = null;
        function step(t){ if(!t0) t0 = t; var p = Math.min(1, (t - t0) / 1100); b.textContent = Math.round(end * (1 - Math.pow(1 - p, 3))); if(p < 1) requestAnimationFrame(step); }
        requestAnimationFrame(step);
      });
    }
  });
  document.addEventListener('click', function(e){
    var c = e.target.closest && e.target.closest('.cred-chip');
    if(c && navigator.clipboard){ navigator.clipboard.writeText(c.textContent).catch(function(){}); }
  });
})();
</script>"""
page = page.replace("</head>", fonts + '\n<style id="ed-style">\n' + css + "\n</style>\n</head>", 1).replace("</body>", script + "\n" + codehl.JS + "\n</body>", 1)
for old in ('<style id="kf-style">', '<style id="kf-tier">'):
    assert old not in page
open(page_path, "w", encoding="utf-8").write(page)
print("composed:", len(page) // 1024, "KB;", page.count('class="entity-link" target'), "entity links;", page.count('class="xref"'), "query links;",
      page.count('class="kf-live"'), "live cards;", page.count('class="dim-row"'), "comparison rows")
