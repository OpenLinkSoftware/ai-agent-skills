#!/usr/bin/env python3
"""Markdown companion (newsletter-ready) for the Euclid moats x VOICE and LOAM collection.
Derived from build_ttl.py's data and the saved live runs, so it stays in parity with the Turtle and the HTML page.
usage: build_md.py  ->  {ROOT}/md/{STEM}.md"""
import json, re, sys, urllib.parse as up
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_ttl as B  # noqa: E402  (data only; the Turtle is written only when build_ttl runs as a script)

OUT = B.ROOT / "md" / (B.STEM + ".md")
RES = "https://linkeddata.uriburner.com/describe/?url="
DAV = "https://linkeddata.uriburner.com/DAV/demos/daas/"
PAGE = DAV + B.STEM + ".html"
TTL_URL = DAV + B.STEM + ".ttl"
enc = lambda s: up.quote(s, safe="")
BASE = B.SRC + "#"
D = "http://dbpedia.org/resource/"


def res(iri):
    return RES + enc(iri)


def L(text, iri):
    return "[%s](%s)" % (text, res(iri))


def me(key):
    return res(BASE + key)


ENTITIES = [
    ("Euclid", BASE + "euclid"), ("semantic layer", BASE + "termSemanticLayer"), ("Beyond LLM Wiki", BASE + "termBeyondLlmWiki"), ("URIBurner weblog", B.WEBLOG), ("ServiceTitan", D + "ServiceTitan"), ("Podium", D + "Podium_(company)"), ("Salesforce", D + "Salesforce"),
    ("ServiceNow", D + "ServiceNow"), ("Databricks", D + "Databricks"), ("LangChain", D + "LangChain"), ("RealPage", D + "RealPage"),
    ("Clayton Christensen", D + "Clayton_Christensen"), ("Harrison Chase", BASE + "personHarrisonChase"), ("Dave Yuan", BASE + "personDaveYuan"),
    ("Benedict Evans", BASE + "personBenedictEvans"), ("System of Action", BASE + "termSystemOfAction"), ("headless system of record", BASE + "termHeadlessRecord"),
    ("write path", BASE + "termWritePath"), ("usage and data loops", BASE + "termUsageLoop"), ("Usage and data loops", BASE + "termUsageLoop"),
    ("static moats", BASE + "termStaticMoat"), ("Static moats", BASE + "termStaticMoat"), ("dynamic moats", BASE + "termDynamicMoat"),
    ("VOICE", B.VOICE), ("LOAM", B.LOAM), ("OPAL", BASE + "opal"), ("Virtuoso", D + "Virtuoso_Universal_Server"),
    ("OpenLink Agent Skills", BASE + "openlinkAgentSkills"), ("RDF Views", BASE + "termRdfView"), ("super-key", BASE + "termSuperKey"),
    ("SPARQL", D + "SPARQL"), ("schema.org", D + "Schema.org"), ("RDF", D + "Resource_Description_Framework"), ("CSV files", D + "Comma-separated_values"),
]
ENTITIES.sort(key=lambda e: -len(e[0]))
IRI_OF = dict(ENTITIES)
ENT_RE = re.compile(r"(?<![\w/.:\[-])(" + "|".join(re.escape(n) for n, _ in ENTITIES) + r")(?![\w\]-])")


class Linker:
    """links each entity at its first mention within a section"""

    def __init__(self):
        self.seen = set()

    def __call__(self, text):
        parts = re.split(r"(\[[^\]]*\]\([^)]*\)|`[^`]*`)", text)
        out = []
        for p in parts:
            if p.startswith("[") or p.startswith("`"):
                out.append(p)
                continue

            def rep(m):
                iri = IRI_OF[m.group(1)]
                if iri in self.seen:
                    return m.group(0)
                self.seen.add(iri)
                return L(m.group(0), iri)
            out.append(ENT_RE.sub(rep, p))
        return "".join(out)


QREF = re.compile(r"\b(Query|Queries)\s+((?:(?:1[01]|[1-9])(?:,\s*|\s+to\s+|\s+and\s+)?)+)")


def xref(text):
    """'Query 7', 'Queries 7 to 11', 'Queries 1, 2, 4, 5 and 11' -> each number links to its card on the published page"""
    def rep(m):
        return m.group(1) + " " + re.sub(r"\b(1[01]|[1-9])\b", lambda x: "[%s](%s#query-%s)" % (x.group(1), PAGE, x.group(1)), m.group(2))
    return QREF.sub(rep, text)


def num(v):
    try:
        f = float(v)
        return "{:,}".format(int(f)) if f == int(f) else v
    except ValueError:
        return None


def cell(v, typ, graph):
    if typ == "uri":
        if v.startswith("http://demo.openlinksw.com/"):
            g = demo_graph(v)
            href = "https://demo.openlinksw.com/describe/?uri=" + enc(v) + ("&graph=" + enc(g) if g else "")
        else:
            href = res(v)
        return "[%s](%s)" % (re.sub(r"^https?://", "", v), href)
    n = num(v)
    return n if n is not None else v.replace("|", "\\|")


GMAP = [("http://demo.openlinksw.com/schemas/", None), ("http://demo.openlinksw.com/BankAiKG/", "http://demo.openlinksw.com/BankAiKG#"),
        ("http://demo.openlinksw.com/databricks/", "http://demo.openlinksw.com/databricks-bakehouse-r2rml#"),
        ("http://demo.openlinksw.com/Northwind/", "http://demo.openlinksw.com/Northwind#"),
        ("http://demo.openlinksw.com/csv_northwind/", "urn:demo.csv:northwind:data")]


def demo_graph(v):
    for pre, g in GMAP:
        if v.startswith(pre):
            if g is None:
                m = re.match(r"(http://demo\.openlinksw\.com/schemas/[^/#]+[/#])", v)
                return m.group(1) if m else ""
            return g
    return ""


GRAPHS = {q[0]: "" for q in B.LIVE}


def result_md(key, lang, runfile, limit=5):
    d = json.load(open(B.RUNS / runfile))
    if lang == "SPARQL":
        vars_, rows = d["result"]["vars"], d["result"]["rows"]
        get = lambda r, v: (r.get(v, {}).get("value", ""), r.get(v, {}).get("type", "literal"))
    else:
        vars_, rows = d["vars"], d["rows"]
        get = lambda r, v: (r.get(v, ""), "uri" if r.get(v, "").startswith("http") else "literal")
    lines = ["| " + " | ".join(vars_) + " |", "|" + "---|" * len(vars_)]
    for r in rows[:limit]:
        lines.append("| " + " | ".join(cell(*get(r, v), GRAPHS[key]) for v in vars_) + " |")
    more = "\n\n*Showing %d of %d rows.*" % (min(limit, len(rows)), len(rows)) if len(rows) > limit else ""
    return "\n".join(lines) + more, len(rows)


md = []
add = md.append
title = "Who Moved the Moat? Systems of Action with VOICE and LOAM"
add("# " + title)
add("")
add("*Static moats are draining. What a System of Action needs to capture value instead, and how VOICE and LOAM supply it, shown by seven live queries and LOAM's own public record.*")
add("")
add("Source: [Dude, Who Moved My Moat?](%s) by %s, The Verticalist, 3 December 2026. "
    "Companion files: [HTML page](%s) · [RDF (Turtle)](%s)" % (B.SRC, L("Euclid", BASE + "euclid"), PAGE, TTL_URL))
add("")

lk = Linker()
abstract = re.sub(r"</?p>", "", re.search(r'schema:abstract \\"\\"\\"(.*?)\\"\\"\\"@en', open(B.__file__).read(), re.S).group(1))
add("## Synopsis")
add("")
_syn = abstract.replace("’", "'")
for _p, _f in B.DECK_LINKS:
    _syn = _syn.replace(_p, "[%s](%s#%s)" % (_p, PAGE, _f), 1)
add(lk(_syn))
add("")

add("## [What a System of Action Needs to Capture Value](%s)" % me("thesis"))
add("")
add("Euclid's flywheel implies three needs. Each is supplied by one part of VOICE and shown by live queries.")
add("")
for i, (k, n, who, d, frag, qs) in enumerate(B.THESIS, 1):
    add("%d. **[%s](%s)**, supplied by %s. %s (%s)" % (i, n, me(k), who, d, ", ".join("Query %s" % q[1:] for q in qs)))
add("")
add("Together, on a headless system of record (a semantic layer over databases, knowledge bases, filesystems and APIs), they are what a System of Action needs to capture value.")
add("")
add("## What Euclid Found, Eighteen Months On")
add("")
for key, t, abstract_s, parts in B.SECTIONS:
    lk = Linker()
    add("### [%s](%s)" % (t, me(key)))
    add("")
    add("**%s.** *%s*" % B.SECTION_STATS[key])
    add("")
    add(lk(abstract_s))
    add("")
    for pk, pt, pd in parts:
        add("- **[%s](%s).** %s" % (pt, me(pk), lk(pd)))
    if parts:
        add("")
add("### [Euclid's Five-Step Playbook](%s)" % me("euclidPlaybook"))
add("")
for i, (k, n, d) in enumerate(B.PLAYBOOK, 1):
    add("%d. **[%s](%s).** %s" % (i, n, me(k), d))
add("")

add("## [Six Moats, Re-scored](%s)" % me("moats"))
add("")
add("Euclid says it re-scored fourteen moats and starts with seven core drivers; its text names these six, each with a direction.")
add("")
add("| Moat | Direction | Kind | Why |")
add("|---|---|---|---|")
for k, n, direction, kind, d in B.MOATS:
    add("| [%s](%s) | %s | %s | %s |" % (n, me(k), direction, kind, d))
add("")

for key, t, abstract_s, parts in B.MESH:
    lk = Linker()
    add("## [%s](%s)" % (t, me(key)))
    add("")
    add(lk(abstract_s))
    add("")
    for pk, pt, pd in parts:
        add("- **[%s](%s).** %s" % (pt, me(pk), lk(pd)))
    if parts:
        add("")
    if key == "secFlywheelBuilt":
        for i, (k, n, d, qs) in enumerate(B.FLYWHEEL, 1):
            add("%d. **[%s](%s).** %s%s" % (i, n, me(k), d, (" (%s)" % ", ".join("Query %s" % q[1:] for q in qs)) if qs else ""))
        add("")
    if key == "secPlaybook":
        add("| Dimension | [Euclid's playbook](%s) | [VOICE and LOAM](%s) | Relation and evidence |" % (me("sourceArticle"), res(B.VOICE)))
        add("|---|---|---|---|")
        for k, name, desc, rel, tier, a, v, qs in B.DIMS:
            add("| [%s](%s) | **%s.** %s | **%s.** %s | *%s.* %s |" % (name, me(k), a[0], a[1], v[0], v[1], rel, tier))
        add("")
    if key == "secLedger":
        add("| Date | Output | Outcome | Rule |")
        add("|---|---|---|---|")
        for k, date, output, outcome, rule, f in B.LEDGER:
            add("| %s | %s | %s | [%s](%s) ([%s](%s%s)) |" % (date, output, outcome, rule, me(k + "Rule"), f, B.HOWTO_GH, f))
        add("")
        add("Standing rules at each commit on main: " + ", ".join("%s: %d" % (d, n) for d, n in B.GROWTH) + "; working copy %s: %d." % B.WORKING)
        add("")
    if key == "secLive":
        add("> **No sign-in needed:** all seven queries run on the public demo.openlinksw.com SPARQL endpoint.")
        add("")
        for i, (k, lang, name, desc, runfile, sqlname, appex) in enumerate(B.LIVE, 1):
            text, rows, ms, run, app = B.run_info(k, lang, runfile, sqlname, appex)
            table, n = result_md(k, lang, runfile)
            add("#### [Query %d: %s](%s) · SPARQL" % (i, name, me(k)))
            add("")
            add(desc)
            add("")
            add("```sparql")
            add(B.beautify(text).strip())
            add("```")
            add("")
            add("Returned %d rows on %s%s." % (n, B.run_date(k)[0], (" in {:,} ms".format(ms)) if ms else ""))
            add("")
            add(table)
            add("")
            add("[Run on demo.openlinksw.com](%s)" % run)
            add("")

lk = Linker()
add("## How-To: [How to build a System of Action with VOICE and LOAM](%s)" % me("howto"))
add("")
add("Eight steps drawn from VOICE and LOAM documentation and the live examples, set against Euclid's playbook.")
add("")
for i, (n, t) in enumerate(B.HOWTO, 1):
    add("%d. **[%s](%s).** %s" % (i, n, me("hs%d" % i), lk(t)))
add("")

add("## [Frequently Asked Questions](%s)" % me("faq"))
add("")
for i, (q, a) in enumerate(B.FAQ, 1):
    lk = Linker()
    add("### [%s](%s)" % (q, me("q%d_faq" % i)))
    add("")
    add("%s ([answer](%s))" % (lk(a), me("a%d_faq" % i)))
    add("")

add("## [Glossary](%s)" % me("glossary"))
add("")
GLOSS_EXTRA = {"<" + B.LOAM + ">": ("LOAM", "Linked Open Agent Memory, the memory of VOICE: how-to steps, how-to files and session records as RDF, loaded through AGENTS.md and validated with SHACL shapes."),
               "<" + B.VOICE + ">": ("VOICE", "The Virtuoso Open Interoperable Context Engine: LOAM for memory, OPAL for the agent surface, and the OpenLink Agent Skills with their tools, loosely coupled to data spaces.")}
for iri, name, desc in B.GLOSSARY:
    if name is None:
        name, desc = GLOSS_EXTRA[iri]
    full = iri[1:-1] if iri.startswith("<") else BASE + iri[1:]
    add("- **[%s](%s):** %s" % (name, res(full), desc))
add("")

add("## Explore the Knowledge Graph")
add("")
add("The interactive Knowledge Graph Explorer and SPARQL Workbench are in the [HTML page](%s). "
    "These queries read this collection's own graph; they return rows once the companion Turtle is loaded at its URIBurner DAV graph IRI." % PAGE)
add("")
for k, name, desc, text in B.QUERIES:
    q = B.beautify(text)
    url = "%s?default-graph-uri=&query=%s&format=%s&timeout=0" % (B.ENDPOINT, up.quote(q, safe=""), up.quote("text/x-html+tr", safe=""))
    add("### [%s](%s)" % (name, me(k)))
    add("")
    add(desc)
    add("")
    add("```sparql")
    add(q.strip())
    add("```")
    add("")
    add("[Run live](%s)" % url)
    add("")

add("## Attribution and Provenance")
add("")
add("- Source: [Dude, Who Moved My Moat?](%s), Euclid, The Verticalist, 3 December 2026; no individual byline appears." % B.SRC)
add("- Notes and mapping by %s. Euclid does not mention VOICE or LOAM; the mapping is this collection's." % L("Kingsley Uyi Idehen", B.KS))
add("- Live queries run anonymously on 3 December 2026 on [demo.openlinksw.com](https://demo.openlinksw.com/sparql); the bank in Queries 3 to 6 is synthetic.")
add("- LOAM figures from the public [agent-rdf-memory folder](%s) on GitHub and its commit history." % B.LOAM_GH)
add("- Companion files: [HTML](%s) · [Turtle](%s)" % (PAGE, TTL_URL))
add("- Generated using [kg-generator](https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/kg-generator), "
    "[rdf-infographic-skill](https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/rdf-infographic-skill) via [Claude Opus 5.5](https://www.anthropic.com/claude) in Claude Code.")
add("- Linked Data resolved via [URIBurner](https://linkeddata.uriburner.com/) ([Virtuoso](https://virtuoso.openlinksw.com/)-backed).")
add("")
add("#CDO #CDIO #CAIO #CIO #CTO #CMO #CxO #AI #Agentic #VerticalAI #SemanticWeb #LinkedData #KnowledgeGraph #DataSpaces")
add("")

# Step 93: expand each acronym at its first prose use (headings, table header rows, code and URLs excluded)
from acronyms import Expander  # noqa: E402


POST_LINKS = []


def link_posts(text):
    for name, url in POST_LINKS:
        text = re.sub(r"(?<!\[)" + re.escape(name) + r"(?![^\[]*\])", "[%s](%s)" % (name, url), text)
    return text


def expand_md(lines):
    ex, out, fence = Expander(), [], False
    for i, line in enumerate(lines):
        nxt = lines[i + 1] if i + 1 < len(lines) else ""
        if line.startswith("```"):
            fence = not fence
            out.append(line)
            continue
        if fence or line.startswith("#") or nxt.startswith("|---"):
            out.append(line)
            continue
        if line.startswith("[") and "](" in line and line.endswith(")"):  # a line of run links only
            out.append(line)
            continue
        parts = re.split(r"(`[^`]*`|\]\([^)]*\))", line)
        out.append("".join(p if (p.startswith("`") or p.startswith("](")) else link_posts(xref(ex.text(p))) for p in parts))
    return out


md = expand_md(md)
OUT.write_text("\n".join(md), encoding="utf-8")
print("wrote", OUT, len("\n".join(md).split()), "words")
