#!/usr/bin/env python3
"""Compose the published page: keep the generator's contract-compliant harness (navigation, HowTo, FAQ, glossary,
KG Explorer, SPARQL Workbench, fragment handling, footer, JSON-LD) and replace the hero and every reading section with
editorial markup (ed.css + ed2.css): Euclid's argument, the six moats, where VOICE and LOAM fit, the flywheel with a
mechanism at each stage, the playbook side by side (Step 183), LOAM's own loop, live proof and limits. Then run the
page-wide passes: entity links, query links, publish URLs, acronym expansion and the IRI-in-results gate.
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
EXT = ' target="_blank" rel="noopener noreferrer"'


def kebab(n):
    return re.sub(r"(?<=[a-z0-9])([A-Z])", lambda m: "-" + m.group(1).lower(), n).lower()


def rl(iri):
    return RES + enc(iri)


def A(text, iri, cls=""):
    return '<a%s href="%s"%s>%s</a>' % (' class="%s"' % cls if cls else "", rl(iri), EXT, esc(text))


def anchor(fid):
    return '<a class="headline-anchor" href="#%s" aria-label="Copy link to this section">&#182;</a>' % fid


def xref_text(t):
    t = esc(t)
    return re.sub(r"\b(Query|Queries)\s+((?:(?:1[01]|[1-9])(?:,\s*|\s+to\s+|\s+and\s+)?)+)",
                  lambda m: m.group(1) + " " + re.sub(r"\b(1[01]|[1-9])\b", lambda x: '<a class="xref" href="#query-%s">%s</a>' % (x.group(1), x.group(1)), m.group(2)), t)


def qchips(qs):
    return "".join('<a class="qchip" href="#query-%s">Query %s</a>' % (q[1:], q[1:]) for q in qs)


MESH = {k: (t, a, parts) for k, t, a, parts in B.MESH}

# ── Hero ──────────────────────────────────────────────────────────────────────
abstract = re.sub(r"</?p>", "", re.search(r'schema:abstract \\"\\"\\"(.*?)\\"\\"\\"@en', open(B.__file__).read(), re.S).group(1))
sents = re.split(r"(?<=\.)\s+(?=[A-Z])", abstract)
lede, rest = " ".join(sents[:2]), " ".join(sents[2:5])
MOAT_PATH = "M480,214 m-330,0 a330,46 0 1,0 660,0 a330,46 0 1,0 -660,0"
HERO_VIZ = (
    '<svg viewBox="0 0 960 300" role="img" aria-label="A castle labelled System of Action on a hill, ringed by a moat: on the left the static moats drain, on the right the dynamic moats fill; beneath, a headless system of record and its data spaces">'
    '<defs>'
    '<linearGradient id="hvMoat" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fbbf24" stop-opacity=".15"/><stop offset=".45" stop-color="#fbbf24" stop-opacity=".35"/>'
    '<stop offset=".55" stop-color="#00b4ff" stop-opacity=".45"/><stop offset="1" stop-color="#00b4ff" stop-opacity=".85"/></linearGradient>'
    '<linearGradient id="hvHill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1d4f7c"/><stop offset="1" stop-color="#0d2338"/></linearGradient>'
    '</defs>'
    # data spaces band (headless system of record)
    '<rect class="hv-band" x="40" y="262" width="880" height="30" rx="15"/>'
    '<text class="hv-band-t" x="480" y="282" text-anchor="middle">SEMANTIC LAYER (ONTOLOGIES) OVER DATABASES &#183; KNOWLEDGE BASES &#183; FILESYSTEMS &#183; APIS</text>'
    + "".join('<line class="hv-link" x1="%d" y1="262" x2="480" y2="196"/>' % x for x in (180, 330, 630, 780))
    # moat
    + '<path d="%s" fill="url(#hvMoat)" class="hv-moat"/>' % MOAT_PATH
    + "".join('<circle class="hv-flow" r="3.2"><animateMotion dur="9s" begin="-%ss" repeatCount="indefinite" path="%s"/></circle>' % (b, MOAT_PATH) for b in ("0", "1.8", "3.6", "5.4", "7.2"))
    # hill and castle
    + '<path d="M300,214 C380,120 580,120 660,214 Z" fill="url(#hvHill)"/>'
    '<g class="hv-castle"><rect x="420" y="92" width="120" height="66" rx="4"/><rect x="408" y="70" width="26" height="88" rx="3"/><rect x="526" y="70" width="26" height="88" rx="3"/>'
    '<rect x="467" y="58" width="26" height="100" rx="3"/><rect x="470" y="124" width="20" height="34" rx="10" class="hv-gate"/></g>'
    '<text class="hv-name" x="480" y="182" text-anchor="middle">SYSTEM OF ACTION</text>'
    # labels
    '<g class="hv-side l"><text x="70" y="128">STATIC MOATS DRAIN</text><text class="s" x="70" y="148">speed &#183; platform lock-in &#183; data gravity</text></g>'
    '<g class="hv-side r"><text x="890" y="128" text-anchor="end">DYNAMIC MOATS FILL</text><text class="s" x="890" y="148" text-anchor="end">usage and data loops &#183; earned trust</text></g>'
    '<g class="hv-chip"><rect x="64" y="30" width="232" height="26" rx="13"/><text x="180" y="48" text-anchor="middle">VOICE &#183; LIVE CONTEXT</text></g>'
    '<g class="hv-chip k"><rect x="664" y="30" width="232" height="26" rx="13"/><text x="780" y="48" text-anchor="middle">LOAM &#183; KNOWLEDGE COMPOUNDS</text></g>'
    '<path class="hv-arrow" d="M296,43 C360,43 380,70 404,92"/><path class="hv-arrow k" d="M664,43 C600,43 580,70 556,92"/>'
    '</svg>')
def deck(text):
    out = esc(text)
    for phrase, frag in B.DECK_LINKS:
        e = esc(phrase)
        if e in out:
            out = out.replace(e, '<a class="deck-link" href="#%s">%s</a>' % (frag, e), 1)
    return out


missing = [p for p, f in B.DECK_LINKS if p not in abstract]
assert not missing, "deck phrases not in the abstract: %s" % missing
hero = (
    '<section class="ed-hero hero" id="hero"><div class="ed-hero-inner">'
    '<div class="ed-hero-eyebrow">Knowledge graph (KG) meshup &#183; Euclid, The Verticalist &#183; 3 December 2026</div>'
    '<h1>Who Moved the Moat? <span class="accent-word">Systems of Action with VOICE and LOAM</span></h1>'
    '<p class="ed-hero-tag">Static moats are draining. A System of Action captures value through live context, knowledge that compounds from outcomes, and action on the write path. Here is how VOICE and LOAM supply all three, shown by queries you can run.</p>'
    '<div class="ed-stats">'
    '<div class="ed-stat"><b data-count="6">6</b><span><a href="#moats">moats re-scored by Euclid</a></span></div>'
    '<div class="ed-stat"><b data-count="8">8</b><span><a href="#flywheel">flywheel stages, each with a mechanism</a></span></div>'
    '<div class="ed-stat"><b data-count="319">319</b><span><a href="#ledger">LOAM rules learned from outcomes, published</a></span></div>'
    '<div class="ed-stat"><b data-count="7">7</b><span><a href="#live">live queries, no sign-in</a></span></div>'
    '</div>'
    '<div class="ed-hero-viz">%s</div>'
    '<div class="ed-hero-meta"><span>Article by Euclid</span><span><a href="%s"%s>Dude, Who Moved My Moat? &#8599;</a></span></div>'
    '<div class="ed-hero-meta"><span>KG curated by <a href="https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/kg-generator"%s>kg-generator</a>, '
    '<a href="https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/rdf-infographic-skill"%s>rdf-infographic-skill</a> and '
    '<a href="https://www.anthropic.com/claude"%s>Claude Opus 5.5</a> on behalf of Kingsley Uyi Idehen</span></div>'
    '</div></section>'
    % (HERO_VIZ, B.SRC, EXT, EXT, EXT, EXT))

# ── The answer: what a System of Action needs, and which part of VOICE supplies it ──
SUPI = {"VOICE": B.VOICE, "LOAM": B.LOAM, "OPAL": BASE + "opal"}
terms = []
for j, (k, n, who, d, frag, qs) in enumerate(B.THESIS, 1):
    terms.append('<div class="eq-term t%d" id="%s"><span class="eq-num">%d</span><h4 class="eq-who">%s</h4><h3>%s%s</h3><p>%s</p>'
                 '<p class="qchips">%s<a class="eq-more" href="#%s">How it works &#8594;</a></p></div>'
                 % (j, kebab(k), j, A(who, SUPI[who]), A(n, BASE + k), anchor(kebab(k)), esc(d), qchips(qs), frag))
ops = ['<span class="eq-op" aria-hidden="true">+</span>'] * 2
eq = ('<div class="eq" role="group" aria-label="Live context plus compounding knowledge plus action on the write path, on a headless system of record, equals value captured by a System of Action">'
      '<div class="eq-row">%s%s%s%s%s<span class="eq-op" aria-hidden="true">=</span>'
      '<div class="eq-result"><h4 class="eq-who">Euclid&#8217;s flywheel</h4><h3>%s</h3><p>Value captured by the product that keeps getting better, not by the cost of leaving.</p></div></div>'
      '<div class="eq-base"><span>on a headless system of record:</span> <a href="#v-data">a semantic layer over databases, knowledge bases, filesystems and APIs</a></div></div>'
      % (terms[0], ops[0], terms[1], ops[1], terms[2], A("System of Action", BASE + "termSystemOfAction")))
answer = ('<section class="ed-section" id="answer"><div class="ed-eyebrow">The answer</div>'
          '<h2>%s%s</h2>'
          '<p class="ed-sub">Euclid&#8217;s flywheel implies three needs. Each is supplied by one part of VOICE and shown by live queries on this page.</p>%s'
          '<div class="ans-short" id="short-version"><h3>The short version%s</h3><p class="lede">%s</p><p>%s</p></div></section>'
          % (A("What a System of Action needs to capture value", BASE + "thesis"), anchor("answer"), eq, anchor("short-version"), deck(lede), deck(rest)))

# ── The article's argument ───────────────────────────────────────────────────
cards = []
for i, (key, title, abstract_s, parts) in enumerate(B.SECTIONS, 1):
    sid = "article-" + kebab(key[3:])
    pts = "".join('<li id="%s"><strong>%s</strong>%s</li>' % (kebab(pk), A(pt, BASE + pk), esc(pd)) for pk, pt, pd in parts)
    fig, note = B.SECTION_STATS[key]
    cards.append('<article class="ac-card" id="%s"><div class="ed-index">%02d &#183; the article</div><div class="ac-fig">%s</div><p class="ac-note">%s</p>'
                 '<h3>%s%s</h3><details class="ac-more"><summary>Read the argument</summary><p>%s</p>%s</details></article>'
                 % (sid, i, esc(fig), esc(note), A(title, BASE + key), anchor(sid), esc(abstract_s), ('<ul class="ed-points">%s</ul>' % pts) if pts else ""))
pb = "".join('<li id="%s"><span class="pb-num">%d</span><div><strong>%s</strong><p>%s</p></div></li>' % (kebab(k), i, A(n, BASE + k), esc(d))
             for i, (k, n, d) in enumerate(B.PLAYBOOK, 1))
quote = ('<figure class="ed-pull"><blockquote>The agents aren&#8217;t dumb. They&#8217;re blind.</blockquote>'
         '<figcaption>Jay Allardyce, Octave, quoted by Euclid</figcaption></figure>')
article = ('<section class="ed-section" id="article"><div class="ed-eyebrow">Act I &#183; What moved</div>'
           '<h2>What Euclid found, eighteen months on%s</h2>'
           '<p class="ed-sub serif">Six parts, each with the figure that carries it, then the five-step playbook the article closes with.</p>'
           '<div class="ac-grid">%s</div>%s'
           '<div class="ed-playbook" id="euclid-playbook"><h3>%s%s</h3><ol class="pb-steps">%s</ol></div></section>'
           % (anchor("article"), "".join(cards), quote, A("Euclid's five-step playbook", BASE + "euclidPlaybook"), anchor("euclid-playbook"), pb))

# ── The six moats ─────────────────────────────────────────────────────────────
LIFE = {"moatLoops": ("scale", "up"), "moatTrust": ("scale", "up"), "moatExpertise": ("inception", "up"),
        "moatSpeed": ("inception", "down"), "moatLockIn": ("scale", "down"), "moatRegulatory": (None, None)}
GROUPS = [("strengthened", "Strengthened", "dyn"), ("mixed", "Mixed", "mix"), ("weakened", "Weakened", "stat")]
cols = []
for code, label, cls in GROUPS:
    tiles = []
    for k, n, direction, kind, d in B.MOATS:
        if direction != code:
            continue
        stage, way = LIFE[k]
        life = ('<span class="mt-life %s">%s at %s</span>' % (way, "&#9650; more weight" if way == "up" else "&#9660; less weight", stage)) if stage else ""
        tiles.append('<div class="mt-tile %s" id="%s"><div class="mt-top"><span class="mt-kind">%s</span>%s</div><h4>%s%s</h4><p>%s</p></div>'
                     % (cls, kebab(k), esc(kind), life, A(n, BASE + k), anchor(kebab(k)), esc(d)))
    cols.append('<div class="mt-col %s"><div class="mt-head"><span class="mt-dot"></span>%s<span class="mt-count">%d</span></div>%s</div>'
                % (cls, label, len(tiles), "".join(tiles)))
MN = {k: n for k, n, *_ in B.MOATS}


def chips(stage, way):
    return "".join('<a class="sh-chip %s" href="#%s">%s %s</a>' % (way, kebab(k), "&#9650;" if way == "up" else "&#9660;", esc(MN[k]))
                   for k, (st, w) in LIFE.items() if st == stage and w == way)


shift = ('<div class="shift" id="weight-shift" role="group" aria-label="Where the weight shifted between Euclid\'s 2025 and 2026 lifecycle charts">'
         '<div class="sh-axis"><span>Inception</span><span class="sh-line" aria-hidden="true"></span><span>Scale</span></div>'
         '<div class="sh-cols"><div class="sh-col"><p class="sh-h up">Gains weight</p>%s<p class="sh-h down">Loses weight</p>%s</div>'
         '<div class="sh-col"><p class="sh-h up">Gains weight</p>%s<p class="sh-h down">Loses weight</p>%s</div></div>'
         '<p class="sh-cap">Directions only, as Euclid describes its updated lifecycle chart; the article gives no values. Regulatory is not placed on the chart.%s</p></div>'
         % (chips("inception", "up"), chips("inception", "down"), chips("scale", "up"), chips("scale", "down"), anchor("weight-shift")))
moats = ('<section class="ed-section" id="moats"><div class="ed-eyebrow">Act I &#183; The scoreboard</div>'
         '<h2>%s%s</h2>'
         '<p class="ed-sub">Euclid says it re-scored fourteen moats and starts with seven core drivers; its text names these six, each with a direction. '
         'The markers show where its updated lifecycle chart moves each one, from inception to scale.</p>'
         '%s<div class="mt-board">%s</div>'
         '<p class="mt-thesis"><span>The shift in one line</span>Customers stay less because leaving hurts, and more because the product keeps getting better.</p></section>'
         % (A("Six moats, re-scored", BASE + "moats"), anchor("moats"), shift, "".join(cols)))

# ── Where VOICE and LOAM fit ──────────────────────────────────────────────────
vt, va, vparts = MESH["secVoice"]
role = {"vLoam": ("mem", "Memory"), "vAgent": ("agent", "Agent surface"), "vSkills": ("skill", "Skills"), "vData": ("data", "Data spaces")}
contain = (
    '<div class="ed-contain" role="img" aria-label="VOICE: memory (LOAM) contains the agent (OPAL), the agent comprises skills, skills comprise tools; data spaces sit outside, loosely coupled">'
    '<p class="ed-contain-cap">How VOICE is composed</p>'
    '<div class="ed-box mem"><span class="ed-box-label">%s &#183; memory</span>'
    '<div class="ed-box agent"><span class="ed-box-label">%s &#183; agent surface</span>'
    '<div class="ed-box skill"><span class="ed-box-label">%s &#183; skills</span>'
    '<div class="ed-box tool">tools: SQL &#183; SPARQL &#183; SPASQL &#183; HTTP &#183; MCP</div></div></div></div>'
    '<div class="ed-couple">loosely coupled to</div>'
    '<div class="ed-box data"><span class="ed-box-label">Data spaces</span>'
    '<div class="ds-kinds"><span>Databases</span><span>Knowledge bases</span><span>Filesystems</span><span>APIs</span></div>'
    '<p class="ds-layer">Semantic layer: ontologies generated per source, aligned with shared vocabularies</p>'
    '<p>Loosely coupled, reached in place at query time: the headless system of record.</p></div>'
    '</div>' % (A("LOAM", B.LOAM), A("OPAL", BASE + "opal"), A("OpenLink Agent Skills", BASE + "openlinkAgentSkills")))
mcards = "".join('<div class="ed-mcard %s" id="%s"><span class="ed-role">%s</span><h3>%s%s</h3><p>%s</p></div>'
                 % (role[pk][0], kebab(pk), role[pk][1], A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in vparts)
split = ('<div class="ck-split" id="context-and-knowledge">'
         '<div class="ck ctx"><span class="ck-tag">Context &#183; VOICE</span><h3>%s%s</h3><p>What an agent has available while doing a task. Live, with a half-life: '
         'VOICE reads it from the data spaces at query time, so there is no snapshot to go stale.</p></div>'
         '<div class="ck-mid" aria-hidden="true">+</div>'
         '<div class="ck know"><span class="ck-tag">Knowledge &#183; LOAM</span><h3>%s</h3><p>The reusable understanding that lets the agent do the task correctly: '
         'what a metric means, which source to trust, how a case is handled. LOAM keeps it as dated, linked rules.</p></div>'
         '<p class="ck-cap">Definitions after Harrison Chase, as adopted by Euclid.</p></div>'
         % (A("Context", BASE + "termContext"), anchor("context-and-knowledge"), A("Knowledge", BASE + "termKnowledge")))
voice = ('<section class="ed-section" id="voice"><div class="ed-eyebrow">Act II &#183; The mechanism</div>'
         '<h2>%s%s</h2><p class="ed-sub">%s</p>%s'
         '<div class="ed-voice-grid">%s<div class="ed-mesh">%s</div></div></section>'
         % (A(vt, BASE + "secVoice"), anchor("voice"), esc(va), split, contain, mcards))

# ── The flywheel, with a mechanism at each stage ─────────────────────────────
ft, fa, _ = MESH["secFlywheelBuilt"]
RING = [k for k, *_ in B.FLYWHEEL if k != "fwHeadless"]
import math  # noqa: E402
CX, CY, RR = 300, 250, 172
fw_nodes, fw_cards = [], []
SHORTN = {"fwLlm": ("Large language", "model"), "fwExpertise": ("Domain", "expertise"), "fwWedge": ("Wedge where", "judgment is dense"),
          "fwOutcomes": ("Outcomes into", "knowledge"), "fwTrust": ("Earned", "trust"), "fwExpansion": ("Expansion into", "more workflows"),
          "fwCompounds": ("Knowledge", "compounds")}
for i, k in enumerate(RING):
    a = -math.pi / 2 + i * 2 * math.pi / len(RING)
    x, y = CX + RR * math.cos(a), CY + RR * math.sin(a)
    l1, l2 = SHORTN[k]
    fw_nodes.append('<a href="#%s" class="fw-node" data-fw="%s"><g><circle cx="%.1f" cy="%.1f" r="44"/><text class="fw-n" x="%.1f" y="%.1f">%d</text>'
                    '<text class="fw-t" x="%.1f" y="%.1f">%s</text><text class="fw-t" x="%.1f" y="%.1f">%s</text></g></a>'
                    % (kebab(k), kebab(k), x, y, x, y - 14, i + 1, x, y + 4, esc(l1), x, y + 19, esc(l2)))
arcs = []
for i in range(len(RING)):
    a0 = -math.pi / 2 + i * 2 * math.pi / len(RING) + 0.30
    a1 = -math.pi / 2 + (i + 1) * 2 * math.pi / len(RING) - 0.30
    arcs.append('<path class="fw-arc" d="M%.1f,%.1f A%d,%d 0 0,1 %.1f,%.1f"/>' % (CX + RR * math.cos(a0), CY + RR * math.sin(a0), RR, RR, CX + RR * math.cos(a1), CY + RR * math.sin(a1)))
fw_svg = ('<svg viewBox="0 0 600 560" role="img" aria-label="Euclid\'s updated flywheel: seven stages in a ring around a System of Action, on a headless system of record">'
          '<defs><marker id="fwHead" viewBox="0 0 10 10" refX="7" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" class="fw-head"/></marker></defs>'
          '<circle class="fw-ring" cx="%d" cy="%d" r="%d"/>%s'
          '<circle class="fw-dot" r="5"><animateMotion dur="14s" repeatCount="indefinite" path="M%d,%d a%d,%d 0 1,1 -0.1,0"/></circle>'
          '<g class="fw-core"><circle cx="%d" cy="%d" r="78"/><text x="%d" y="%d">SYSTEM</text><text x="%d" y="%d">OF ACTION</text></g>'
          '<text class="fw-strike" x="%d" y="%d">data gravity &amp; lock-in</text><text class="fw-gain" x="300" y="292">knowledge compounds</text>'
          '%s'
          '<a href="#fw-headless" class="fw-node base" data-fw="fw-headless"><g><rect x="40" y="500" width="520" height="44" rx="22"/>'
          '<text class="fw-t" x="300" y="527">8 &#183; Headless system of record: portable plumbing</text></g></a>'
          '<path class="fw-up" d="M300,500 L300,%d"/>'
          '</svg>' % (CX, CY, RR, "".join(arcs), CX, CY - RR, RR, RR, CX, CY, CX, CY - 18, CX, CY + 2, CX, CY + 26,
                      "".join(fw_nodes), CY + 78))
for i, (k, n, d, qs) in enumerate(B.FLYWHEEL, 1):
    fw_cards.append('<div class="fw-card" id="%s" data-fw="%s"><span class="fw-num">%d</span><div><h4>%s%s</h4><p>%s</p>%s</div></div>'
                    % (kebab(k), kebab(k), i, A(n, BASE + k), anchor(kebab(k)), esc(d), ('<p class="qchips">%s</p>' % qchips(qs)) if qs else ""))
flywheel = ('<section class="ed-section" id="flywheel"><div class="ed-eyebrow">Act II &#183; The flywheel</div><h2>%s%s</h2><p class="ed-sub">%s '
            'Select a stage to see its mechanism.</p>'
            '<div class="fw-wrap"><div class="fw-viz">%s</div><div class="fw-cards">%s</div></div></section>'
            % (A(ft, BASE + "flywheel"), anchor("flywheel"), esc(fa), fw_svg, "".join(fw_cards)))

# ── Playbook side by side: dual presentation to spec ─────────────────────────
def relcls(rel):
    return "same" if rel == "both address" else "comp"


def evidence(k, tier):
    chips = ['<a class="ev-cite" href="%s"%s>Euclid article</a>' % (rl(BASE + "sourceArticle"), EXT)]
    return '<div class="ev"><span class="ev-label">Evidence</span><span>%s</span><span class="ev-cites">%s</span></div>' % (xref_text(tier), "".join(chips))


ENT = [("factory", "Euclid's playbook", BASE + "sourceArticle", "The Verticalist"), ("voice", "VOICE and LOAM", B.VOICE, "OpenLink context engine")]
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
table = ('<div class="comparison-table-view" role="region" aria-label="Playbook matrix for larger screens">'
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
cards_view = ('<div class="comparison-cards-view" role="region" aria-label="Playbook cards for smaller screens">'
              '<p class="ed-view-hint">Each card lists all ten dimensions for one side.</p><div class="comparison-cards">%s</div></div>' % "".join(ccards))
pt_, pa_, _ = MESH["secPlaybook"]
playbook = ('<section class="ed-section" id="playbook"><div class="ed-eyebrow" id="dimensions">Act II &#183; Side by side</div>'
            '<h2>%s%s</h2><p class="ed-sub">%s</p>'
            '<div class="ed-legend"><span class="ed-rel same">both address</span><span class="ed-rel comp">complementary</span></div>'
            '<div class="comparison-wrap" data-comparison-layout="responsive">%s%s</div></section>'
            % (A(pt_, BASE + "secPlaybook"), anchor("playbook"), esc(pa_), table, cards_view))

# ── LOAM's own loop: growth chart and dated ledger ───────────────────────────
lt_, la_, lparts_ = MESH["secLedger"]
pts = B.GROWTH + [B.WORKING]
import datetime as _dt  # noqa: E402
d0 = _dt.date(2026, 6, 20); d1 = _dt.date(2026, 12, 10)
X = lambda d: 70 + (_dt.date.fromisoformat(d) - d0).days / (d1 - d0).days * 840
Y = lambda n: 250 - n / 400 * 210
line = " ".join("%s%.1f,%.1f" % ("M" if i == 0 else "L", X(d), Y(n)) for i, (d, n) in enumerate(B.GROWTH))
area = line + " L%.1f,250 L%.1f,250 Z" % (X(B.GROWTH[-1][0]), X(B.GROWTH[0][0]))
grid = "".join('<line class="gc-grid" x1="70" x2="910" y1="%.1f" y2="%.1f"/><text class="gc-y" x="60" y="%.1f">%d</text>' % (Y(v), Y(v), Y(v) + 4, v) for v in (0, 100, 200, 300, 400))
months = "".join('<text class="gc-x" x="%.1f" y="272">%s</text>' % (X(d), lab) for d, lab in
                 [("2026-07-01", "Jul"), ("2026-08-01", "Aug"), ("2026-09-01", "Sep"), ("2026-10-01", "Oct"), ("2026-11-01", "Nov"), ("2026-12-01", "Dec")])
dots = "".join('<g class="gc-pt"><circle cx="%.1f" cy="%.1f" r="6"/><text class="gc-v" x="%.1f" y="%.1f">%d</text></g>' % (X(d), Y(n), X(d), Y(n) - 13, n) for d, n in B.GROWTH)
wd, wn = B.WORKING
work = ('<path class="gc-dash" d="M%.1f,%.1f L%.1f,%.1f"/><g class="gc-pt work"><circle cx="%.1f" cy="%.1f" r="6"/><text class="gc-v" x="%.1f" y="%.1f">%d</text></g>'
        % (X(B.GROWTH[-1][0]), Y(B.GROWTH[-1][1]), X(wd), Y(wn), X(wd), Y(wn), X(wd) - 4, Y(wn) - 13, wn))
ledger_marks = "".join('<line class="gc-mark" x1="%.1f" x2="%.1f" y1="40" y2="250"/><text class="gc-mk" x="%.1f" y="34">%d</text>' % (X(d), X(d), X(d), i)
                       for i, (k, d, *_r) in enumerate(B.LEDGER, 1))
chart = ('<figure class="gc" id="rule-growth"><svg viewBox="0 0 960 290" role="img" aria-label="LOAM standing rules over time: 105 on 1 July, 169 on 31 July, 262 on 26 August, 304 on 28 September, 317 on 13 October, 319 on 20 November 2026 (published), 375 on 3 December (working copy)">'
         '<defs><linearGradient id="gcFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" class="gc-s0"/><stop offset="1" class="gc-s1"/></linearGradient></defs>'
         '%s%s%s<path class="gc-area" d="%s"/><path class="gc-line" d="%s"/>%s%s</svg>'
         '<figcaption>%s%s Standing rules in LOAM&#8217;s preferences.ttl at each commit on main (solid) and in the working copy on 3 December (open circle). Numbered lines mark the five reviews below.</figcaption></figure>'
         % (grid, months, ledger_marks, area, line, dots, work, A("LOAM standing rules over time", BASE + "ruleGrowth"), anchor("rule-growth")))
entries = []
for i, (k, date, output, outcome, rule, f) in enumerate(B.LEDGER, 1):
    entries.append('<li class="lg-entry" id="%s"><span class="lg-num">%d</span><div class="lg-body"><time datetime="%s">%s</time>%s'
                   '<div class="lg-flow"><div class="lg-step out"><span>Output</span><p>%s</p></div><div class="lg-arrow" aria-hidden="true">&#8594;</div>'
                   '<div class="lg-step oc"><span>Outcome</span><p>%s</p></div><div class="lg-arrow" aria-hidden="true">&#8594;</div>'
                   '<div class="lg-step rl"><span>Rule</span><p>%s <a class="lg-file" href="https://github.com/OpenLinkSoftware/ai-agent-skills/blob/main/agent-rdf-memory/howto/%s"%s>%s &#8599;</a></p></div></div></div></li>'
                   % (kebab(k), i, date, _dt.date.fromisoformat(date).strftime("%-d %B %Y"), anchor(kebab(k)), esc(output), esc(outcome), A(rule, BASE + k + "Rule"), f, EXT, esc(f)))
weblog_links = ('<p class="lg-links" id="weblog-links">See it at work: <a href="%s"%s>the URIBurner weblog &#8599;</a> &#183; <a href="%s"%s>Beyond LLM Wiki, the pattern &#8599;</a> &#183; <a href="%s"%s>the post reviewed on 21 November &#8599;</a></p>'
                % (B.WEBLOG, EXT, B.POST_BLW, EXT, B.POST_KF, EXT))
lfind = "".join('<div class="ed-finding" id="%s"><h3>%s%s</h3><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in lparts_)
ledger = ('<section class="ed-section" id="ledger"><div class="ed-eyebrow">Act III &#183; Knowledge compounds</div><h2>%s%s</h2><p class="ed-sub">%s</p>'
          '%s<div class="ed-findings">%s</div>%s<ol class="lg-list">%s</ol></section>'
          % (A(lt_, BASE + "secLedger"), anchor("ledger"), esc(la_), chart, lfind, weblog_links, "".join(entries)))

# ── Live proof ────────────────────────────────────────────────────────────────
GMAP = [("http://demo.openlinksw.com/schemas/", None), ("http://demo.openlinksw.com/BankAiKG/", "http://demo.openlinksw.com/BankAiKG#"),
        ("http://demo.openlinksw.com/databricks/", "http://demo.openlinksw.com/databricks-bakehouse-r2rml#"),
        ("http://demo.openlinksw.com/Northwind/", "http://demo.openlinksw.com/Northwind#"),
        ("http://demo.openlinksw.com/csv_northwind/", "urn:demo.csv:northwind:data")]


def demo_graph(v):
    for pre, g in GMAP:
        if v.startswith(pre):
            if g is None:  # an ontology term: its graph is its schema folder
                m = re.match(r"(http://demo\.openlinksw\.com/schemas/[^/#]+[/#])", v)
                return m.group(1) if m else ""
            return g
    return ""


def cell_link(v):
    if v.startswith("http://demo.openlinksw.com/"):
        g = demo_graph(v)
        href = "https://demo.openlinksw.com/describe/?uri=" + enc(v) + ("&graph=" + enc(g) if g else "")
    else:
        href = RES + enc(v)
    short = "/".join(re.sub(r"^https?://[^/]+/?", "", v).rstrip("/").split("/")[-2:]) or v  # compact tail; full IRI in title and href
    return '<a class="iri" href="%s" title="%s"%s>%s</a>' % (esc(href), esc(v), EXT, esc(short))


def fmt_num(v):
    try:
        f = float(v)
        return "{:,}".format(int(f)) if f == int(f) else v
    except ValueError:
        return None


def result_table(runfile, limit=5):
    d = json.load(open(B.RUNS / runfile))
    vars_, rws = d["result"]["vars"], d["result"]["rows"]
    head = "".join('<th scope="col">%s</th>' % esc(v) for v in vars_)
    body = []
    for r in rws[:limit]:
        tds = []
        for v in vars_:
            val, typ = r.get(v, {}).get("value", ""), r.get(v, {}).get("type", "literal")
            if typ == "uri":
                tds.append("<td>%s</td>" % cell_link(val))
            else:
                nn = fmt_num(val)
                tds.append('<td class="num">%s</td>' % nn if nn is not None else ("<td><span class=\"clip\" title=\"%s\">%s</span></td>" % (esc(val), esc(val)) if len(val) > 80 else "<td>%s</td>" % esc(val)))
        body.append("<tr>%s</tr>" % "".join(tds))
    more = ('<p class="kf-more">Showing %d of %d rows.</p>' % (min(limit, len(rws)), len(rws))) if len(rws) > limit else ""
    return ('<div class="kf-table-wrap"><table class="kf-result"><thead><tr>%s</tr></thead><tbody>%s</tbody></table></div>%s' % (head, "".join(body), more)), len(rws)


qcards = []
for i, (k, lang, name, desc, runfile, sqlname, appex) in enumerate(B.LIVE, 1):
    text, rws, ms, run, app = B.run_info(k, lang, runfile, sqlname, appex)
    tbl, n = result_table(runfile, limit=3)
    assert "describe/?" in tbl, "Query %d returns no IRI in its results" % i  # IRI-in-solution gate
    code = codehl.render(B.beautify(text), "SPARQL", "Runs on demo.openlinksw.com, no sign-in", run)
    qcards.append('<article class="kf-live" id="query-%d"><div class="kf-head"><span class="qcard-title">%s%s</span><span class="lang-badge lang-sparql">SPARQL</span></div>'
                  '<div class="sparql-body"><p class="kf-desc">%s</p>%s'
                  '<p class="kf-rows">Returned %d rows on %s%s.</p>%s</div></article>'
                  % (i, A("Query %d: %s" % (i, name), BASE + k), anchor("query-%d" % i), esc(desc), code, n,
                     B.run_date(k)[0], (" in %s ms" % "{:,}".format(ms)) if ms else "", tbl))
lt, la, lparts = MESH["secLive"]
findings = "".join('<div class="ed-finding" id="%s"><h3>%s%s</h3><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), xref_text(pd)) for pk, pt, pd in lparts)
outcome_viz = ('<div class="oc-viz" id="outcome-bars" aria-label="Query 4: mortgage underwriting 4 recommendations, 2 human overrides; business loan underwriting 4 recommendations, 1 override">'
               + "".join('<div class="oc-row"><span class="oc-l">%s</span><div class="oc-bar"><span class="oc-rec" style="width:100%%">%s recommendations</span>'
                         '<span class="oc-ov" style="width:%d%%">%s overridden</span></div></div>'
                         % (esc(r["useCase"]["value"]), r["recommendations"]["value"], int(r["humanOverrides"]["value"]) * 100 // int(r["recommendations"]["value"]), r["humanOverrides"]["value"])
                         for r in json.load(open(B.RUNS / "q4-outputs-outcomes.json"))["result"]["rows"])
               + '<p class="oc-cap">Outputs and outcomes from <a class="xref" href="#query-4">Query 4</a>: each override is a signal the next recommendation can learn from.</p></div>')
signin = ('<p class="signin-note"><strong>No sign-in needed:</strong> all seven queries run on the public demo.openlinksw.com SPARQL endpoint. '
          'Every hyperlink in the results opens its description page.</p>')
live = ('<section class="ed-section" id="live"><div class="ed-eyebrow">Act III &#183; Proof that runs</div><h2>%s%s</h2><p class="ed-sub">%s</p>'
        '<div class="ed-findings">%s</div>%s<h3 class="qh" id="live-queries">Seven SPARQL queries on demo.openlinksw.com%s</h3>%s<div class="kf-grid">%s</div></section>'
        % (A(lt, BASE + "secLive"), anchor("live"), esc(la), findings, outcome_viz, anchor("live-queries"), signin, "".join(qcards)))

nt, na, nparts = MESH["secNotBuilt"]
limits = "".join('<div class="ed-limit" id="%s"><h3>%s%s</h3><p>%s</p></div>' % (kebab(pk), A(pt, BASE + pk), anchor(kebab(pk)), esc(pd)) for pk, pt, pd in nparts)
notbuilt = ('<section class="ed-section" id="not-built"><div class="ed-eyebrow">Limits</div><h2>%s%s</h2><p class="ed-sub">%s</p><div class="ed-limits">%s</div></section>'
            % (A(nt, BASE + "secNotBuilt"), anchor("not-built"), esc(na), limits))

# ── HowTo layered pipeline (three bands) ─────────────────────────────────────
SHORT = ["Records in place", "Shared vocabularies", "Load knowledge", "Wedge at the decision", "Outputs beside outcomes", "Corrections into rules", "Reuse first", "Open trust surface"]
LAYER = ["data"] * 3 + ["know"] * 3 + ["mem"] * 2
POS = [(150, 92), (480, 92), (810, 92), (150, 248), (480, 248), (810, 248), (320, 404), (640, 404)]


def hz_node(i):
    x, y = POS[i]
    return ('<a href="%s"%s><g class="hz-node %s"><circle cx="%d" cy="%d" r="21"/>'
            '<text class="hz-num" x="%d" y="%d">%d</text><text class="hz-text" x="%d" y="%d">%s</text></g></a>'
            % (rl(BASE + "hs%d" % (i + 1)), EXT, LAYER[i], x, y, x, y + 5, i + 1, x, y + 40, esc(SHORT[i])))


howto_viz = ('<div class="ed-howto-viz"><svg viewBox="0 0 960 470" role="img" aria-label="The eight steps in three layers: foundation, loop, compounding">'
             '<rect class="hz-band data" x="16" y="14" width="928" height="132" rx="16"/><text class="hz-label data" x="38" y="40">FOUNDATION</text><text class="hz-sub" x="38" y="56">records in place &#183; shared terms &#183; memory loaded</text>'
             '<rect class="hz-band know" x="16" y="170" width="928" height="132" rx="16"/><text class="hz-label know" x="38" y="196">THE LOOP</text><text class="hz-sub" x="38" y="212">decide &#183; record the outcome &#183; learn the rule</text>'
             '<rect class="hz-band mem" x="16" y="326" width="928" height="132" rx="16"/><text class="hz-label mem" x="38" y="352">COMPOUNDING</text><text class="hz-sub" x="38" y="368">reuse &#183; provenance &#183; identity &#183; access</text>'
             '<path class="hz-flow" d="M150,92 H810 M810,92 C810,170 150,170 150,248 M150,248 H810 M810,248 C810,326 320,326 320,404 M320,404 H640"/>'
             + "".join(hz_node(i) for i in range(8)) + '</svg></div>')


# ── Splice: replace hero and reading sections, reorder, insert HowTo diagram ───
def cut(pg, sid):
    m = re.search(r'<section\b[^>]*\bid="%s"[^>]*>' % re.escape(sid), pg)
    assert m, "section " + sid
    end = pg.index("</section>", m.end()) + len("</section>")
    return pg[:m.start()] + pg[end:], m.start()


for _key in ["thesis", "synopsis", "comparison", "opening", "static-dynamic", "erosion", "context", "flywheel", "castle", "euclid-playbook", "moats",
             "voice", "flywheel-built", "playbook", "ledger", "live", "not-built"]:
    if re.search(r'<section\b[^>]*\bid="%s"' % re.escape(_key), page):
        page, _ = cut(page, _key)
page, hpos = cut(page, "hero")
page = page[:hpos] + hero + answer + article + moats + voice + flywheel + playbook + ledger + live + notbuilt + page[hpos:]
m = re.search(r'(<section\b[^>]*\bid="howto"[^>]*>.*?</div>)', page, re.S)
assert m
page = page[:m.end()] + howto_viz + page[m.end():]

NAV = [("hero", "Overview"), ("answer", "The answer"), ("article", "What moved"), ("moats", "Six moats"), ("voice", "VOICE and LOAM"), ("flywheel", "The flywheel"),
       ("playbook", "Side by side"), ("ledger", "Knowledge compounds"), ("live", "Proof that runs"), ("not-built", "Limits"), ("howto", "How-To"),
       ("faq", "FAQ"), ("glossary", "Glossary"), ("kg-explorer", "Knowledge Graph Explorer"), ("sparql-explorer", "SPARQL Workbench")]
navhtml = "".join('<a href="#%s" class="section-link">%s</a>' % (i, esc(t)) for i, t in NAV)
page = re.sub(r'(<div id="nav-links">).*?(</div>)', lambda mm: mm.group(1) + navhtml + mm.group(2), page, count=1, flags=re.S)

# ── Page-wide passes ──────────────────────────────────────────────────────────
ENTITIES = [
    ("Euclid", BASE + "euclid"), ("semantic layer", BASE + "termSemanticLayer"), ("Beyond LLM Wiki", BASE + "termBeyondLlmWiki"), ("URIBurner weblog", B.WEBLOG), ("The Verticalist", BASE + "verticalist"), ("ServiceTitan", D + "ServiceTitan"), ("Podium", D + "Podium_(company)"),
    ("Salesforce", D + "Salesforce"), ("ServiceNow", D + "ServiceNow"), ("Procore", D + "Procore"), ("Epic", D + "Epic_Systems"), ("Databricks", D + "Databricks"),
    ("Microsoft", D + "Microsoft"), ("LangChain", D + "LangChain"), ("RealPage", D + "RealPage"),
    ("Clayton Christensen", D + "Clayton_Christensen"), ("Harrison Chase", BASE + "personHarrisonChase"), ("Dave Yuan", BASE + "personDaveYuan"),
    ("Benedict Evans", BASE + "personBenedictEvans"), ("Evan Armstrong", BASE + "personEvanArmstrong"), ("Jay Allardyce", BASE + "personJayAllardyce"),
    ("System of Action", BASE + "termSystemOfAction"), ("headless system of record", BASE + "termHeadlessRecord"), ("write path", BASE + "termWritePath"),
    ("usage and data loops", BASE + "termUsageLoop"), ("Usage and data loops", BASE + "termUsageLoop"), ("static moats", BASE + "termStaticMoat"),
    ("Static moats", BASE + "termStaticMoat"), ("dynamic moats", BASE + "termDynamicMoat"), ("system of record", D + "System_of_record"),
    ("switching costs", D + "Switching_barriers"), ("motte-and-bailey castle", D + "Motte-and-bailey_castle"), ("Vertical AI", D + "Vertical_market_software"),
    ("VOICE", B.VOICE), ("LOAM", B.LOAM), ("OPAL", BASE + "opal"), ("Virtuoso", D + "Virtuoso_Universal_Server"),
    ("OpenLink Agent Skills", BASE + "openlinkAgentSkills"), ("RDF Views", BASE + "termRdfView"), ("super-key", BASE + "termSuperKey"),
    ("SPARQL", D + "SPARQL"), ("schema.org", D + "Schema.org"), ("large language model", D + "Large_language_model"),
    ("RDF", D + "Resource_Description_Framework"), ("MCP", D + "Model_Context_Protocol"), ("CSV files", D + "Comma-separated_values"),
    ("ODBC", D + "Open_Database_Connectivity"), ("WebID", D + "WebID"), ("provenance", D + "Provenance"), ("GitHub", D + "GitHub"),
    ("attribute-based", BASE + "termAbac"),
]
ENTITIES.sort(key=lambda e: -len(e[0]))
iri_of = dict(ENTITIES)
ent_re = re.compile(r"(?<![\w/.:-])(" + "|".join(re.escape(n) for n, _ in ENTITIES) + r")(?![\w-])")
SKIP_TAGS = {"a", "pre", "code", "h1", "h2", "h3", "h4", "summary", "script", "style", "button", "textarea", "select", "option", "label", "th", "td",
             "figcaption", "cite", "table", "svg", "blockquote", "time"}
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
css = open(HERE / "ed.css", encoding="utf-8").read() + "\n" + open(HERE / "ed2.css", encoding="utf-8").read() + "\n" + codehl.CSS
script = """<script id="ed-behaviour">
(function(){
  function visible(el){return !!(el && el.offsetParent !== null);}
  function go(){
    var h = decodeURIComponent(location.hash.slice(1)); if(!h) return;
    var el = document.getElementById(h);
    if(el && !visible(el) && el.matches && el.matches('tr.dim-row')){   /* playbook row hidden at phone width: use its card row */
      var alt = document.querySelector('.comp-row[data-dim="' + h + '"]'); if(alt) el = alt;
    }
    if(!el) return;
    for(var n = el; n; n = n.parentElement){ if(n.tagName === 'DETAILS') n.open = true; }
    if(el.dataset && el.dataset.fw){ pick(el.dataset.fw); }
    el.scrollIntoView({block:'start'});
  }
  function pick(id){
    document.querySelectorAll('[data-fw]').forEach(function(n){ n.classList.toggle('on', n.getAttribute('data-fw') === id); });
  }
  document.addEventListener('mouseover', function(e){
    var n = e.target.closest && e.target.closest('[data-fw]'); if(n) pick(n.getAttribute('data-fw'));
  });
  document.addEventListener('focusin', function(e){
    var n = e.target.closest && e.target.closest('[data-fw]'); if(n) pick(n.getAttribute('data-fw'));
  });
  document.addEventListener('click', function(e){
    var n = e.target.closest && e.target.closest('a.fw-node');
    if(n && window.matchMedia('(min-width: 900px)').matches){   /* side-by-side layout: highlight the card instead of jumping */
      e.preventDefault(); var id = n.getAttribute('data-fw'); pick(id);
      history.replaceState(null, '', '#' + id);
      var c = document.getElementById(id); if(c && c.scrollIntoViewIfNeeded) c.scrollIntoViewIfNeeded(); else if(c) c.scrollIntoView({block:'nearest'});
    }
  });
  window.addEventListener('hashchange', go); document.addEventListener('DOMContentLoaded', go);
  /* reading progress bar with the current act */
  document.addEventListener('DOMContentLoaded', function(){
    var bar = document.createElement('div'); bar.className = 'read-progress'; bar.setAttribute('aria-hidden', 'true');
    bar.innerHTML = '<span class="rp-fill"></span><span class="rp-act"></span>'; document.body.appendChild(bar);
    var fill = bar.firstChild, act = bar.lastChild;
    var marks = [['answer','The answer'],['article','Act I · What moved'],['voice','Act II · How'],['ledger','Act III · Proof'],['not-built','Limits'],['howto','Reference']]
      .map(function(m){ return [document.getElementById(m[0]), m[1]]; }).filter(function(m){ return m[0]; });
    function upd(){
      var h = document.documentElement, p = h.scrollTop / Math.max(1, h.scrollHeight - h.clientHeight);
      fill.style.width = (p * 100).toFixed(1) + '%'; var cur = '';
      marks.forEach(function(m){ if(m[0].getBoundingClientRect().top < 140) cur = m[1]; });
      act.textContent = cur; bar.classList.toggle('show', !!cur);
    }
    window.addEventListener('scroll', upd, {passive:true}); upd();
  });
  /* count-up on the hero numbers, skipped when reduced motion is preferred */
  document.addEventListener('DOMContentLoaded', function(){
    if(window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    document.querySelectorAll('.ed-stat b[data-count]').forEach(function(b){
      var end = +b.getAttribute('data-count'), t0 = null;
      function step(t){ if(!t0) t0 = t; var p = Math.min(1, (t - t0) / 1100); b.textContent = Math.round(end * (1 - Math.pow(1 - p, 3))); if(p < 1) requestAnimationFrame(step); }
      requestAnimationFrame(step);
    });
  });
})();
</script>"""
page = page.replace("</head>", fonts + '\n<style id="ed-style">\n' + css + "\n</style>\n</head>", 1).replace("</body>", script + "\n" + codehl.JS + "\n</body>", 1)
open(page_path, "w", encoding="utf-8").write(page)
print("composed:", len(page) // 1024, "KB;", page.count('class="entity-link" target'), "entity links;", page.count('class="xref"'), "query links;",
      page.count('class="kf-live"'), "live cards;", page.count('class="dim-row"'), "playbook rows")
