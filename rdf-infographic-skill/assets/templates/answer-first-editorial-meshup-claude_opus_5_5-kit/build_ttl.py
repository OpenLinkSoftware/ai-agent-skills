#!/usr/bin/env python3
"""RDF companion: Euclid, 'Dude, Who Moved My Moat?' (The Verticalist, 3 December 2026), read with VOICE and LOAM.
Source read in full on 2026-12-03 (no individual byline; written as Euclid). The article names six moats with a direction
and leaves the other moats of its fourteen unnamed in its text, so only those six are modeled. DBpedia IRIs are used only
where a dbpedia.org/sparql check on 2026-12-03 returned triples. Live results come from runs/*.json: anonymous SPARQL on
demo.openlinksw.com, run on 2026-12-03. LOAM figures come from the public ai-agent-skills repository (commits on main)
and from the working copy on 2026-12-03."""
import datetime, json, pathlib, re, sys, urllib.parse as up

sys.path.insert(0, "/Users/kidehen/Documents/Management/Development/ai-agent-skills/kg-generator/scripts")
from beautify_query import beautify  # noqa: E402


def lit(s):
    s = s.replace("’", "'").replace("‘", "'").replace("“", "'").replace("”", "'")
    if len(s.split()) > 20 or "\n" in s:
        return '"""' + s.replace("\\", "\\\\").replace('"""', "'''") + '"""@en'
    return '"' + s.replace("\\", "\\\\").replace('"', "'") + '"@en'


class R(str):
    """raw Turtle term"""


def emit(subj, types, props):
    out = ["%s a %s ;" % (subj, ", ".join(types))]
    for p, v in props:
        for x in (v if isinstance(v, list) else [v]):
            out.append("    %s %s ;" % (p, x if isinstance(x, R) else lit(x)))
    out[-1] = out[-1][:-1] + "."
    return "\n" + "\n".join(out) + "\n"


def refs(*names):
    return ", ".join(names)


HERE = pathlib.Path(__file__).resolve().parent
RUNS = HERE / "runs"
ROOT = pathlib.Path("/Users/kidehen/Documents/LLMs/Claude Generated")
STEM = "euclid-moats-systems-of-action-voice-loam-meshup-claude_opus_5_5-1"
OUT = ROOT / "rdf" / (STEM + ".ttl")
SRC = "https://insights.euclid.vc/p/dude-who-moved-my-moat"
GRAPH = "https://linkeddata.uriburner.com/DAV/demos/daas/" + STEM + ".ttl"
ENDPOINT = "https://linkeddata.uriburner.com/sparql"
DEMO = "https://demo.openlinksw.com/sparql"
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
D = "http://dbpedia.org/resource/"
BASE = SRC + "#"
KS = "https://www.linkedin.com/in/kidehen#this"
VOICE = "https://www.openlinksw.com/voice/#this"
LOAM = "https://www.openlinksw.com/loam/#this"
GH = "https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/"
ARM = GH + "agent-rdf-memory#this"
KGG = GH + "kg-generator#this"
RIS = GH + "rdf-infographic-skill#this"
HOWTO_GH = "https://github.com/OpenLinkSoftware/ai-agent-skills/blob/main/agent-rdf-memory/howto/"
LOAM_GH = "https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/agent-rdf-memory"
RUN_DAY = ("3 December 2026", "2026-12-03")
WEBLOG = "https://linkeddata.uriburner.com/weblog/"
POST_BLW = WEBLOG + "?post=beyond-llm-wiki-and-query-claude_sonnet_5_5.html"
POST_KF = WEBLOG + "?post=langchain-knowledge-factory-vs-voice-meshup-claude_opus_5_5-1.html"

# ── The Euclid article, section by section ──────────────────────────────────────
SECTIONS = [
    ("secOpening", "Opening: a partner cut off, a migration in three days",
     "On 12 August ServiceTitan, a dominant system of record for field services, ended its integration with Podium, a partner of nine years with 1,000 shared customers. Podium booked more than 100 demos of its own field-service platform within 24 hours and announced it two weeks later. Its CEO said moving a customer off ServiceTitan once took three to four months and now takes about one, and that one large customer moved in three days. Euclid's thesis: customers stay less because leaving hurts and more because the product keeps getting better.",
     [("pTwoShifts", "Two shifts since July 2025",
       "Static moats (a product lead, a better interface, a well-structured database) weakened, while dynamic moats (product loops that power data advantages, and network effects) strengthened. And moats no longer work alone: Tidemark's Dave Yuan calls the pillars interdependent, so one failing unwinds the rest faster."),
      ("pRescore", "Fourteen moats, re-scored",
       "In 2025 Euclid mapped fourteen prospective moats for Vertical AI. Eighteen months later it re-scores them and starts with the seven core drivers, marking each as strengthened, weakened or held.")]),
    ("secStaticDynamic", "Static moats and dynamic moats",
     "Usage and data loops, and brand and trust, strengthened: both are dynamic and cannot be exported to a CSV file. Regulatory moats sit in between, since licenses are static while ongoing compliance is dynamic and action-based. Domain expertise is both: founding-team knowledge is static and helps early trust, while a forward-deployed link between accounts and product teams is dynamic and needed to mine judgment.",
     []),
    ("secErosion", "How agents erode static moats",
     "Better frontier models and coding and computer-use agents attack static moats on two fronts: the time it takes to build, and the friction of switching.",
     [("pLeadTime", "Agents collapsed lead time",
       "A head start that once bought a year now buys a quarter or a few weeks. Within ninety days meeting notetakers became dictation apps and dictation apps became notetakers, so a feature lead is rented time."),
      ("pSwitching", "Agents are eroding switching costs",
       "Agents map schemas and clean records, so migration is faster, although inertia remains, especially in the enterprise. Incumbents respond by opening up (Salesforce's Headless 360 exposes data, workflows and permissions as APIs, MCP tools and command-line tools) or by walling off (ServiceTitan tightened its partner program). ServiceNow launched a tool to pull customers off Salesforce."),
      ("pMargin", "Where does the margin go?",
       "If coding agents commoditize interfaces and databases, Clayton Christensen's law of conservation of attractive profits says the margin moves to an adjacent layer. Systems of record are pushed down the stack and risk becoming middleware.")]),
    ("secContext", "Context, knowledge and earned trust",
     "Octave's product chief, after its acquisition of Cerebre, put it this way: industrial AI has a context problem, not a model problem. Live context has a half-life, so a three-month-old snapshot is a history lesson. Euclid adopts LangChain's Harrison Chase's split: context is what an agent has while doing a task; knowledge is the reusable understanding that lets it do the task correctly.",
     [("pOutcomes", "Outputs and outcomes",
       "Agents need inputs and context to act, and outputs and outcomes to improve. A medical claim submitted is an output; whether the payer approved or denied it, and why, is the outcome that improves the next claim."),
      ("pWedge", "Where to wedge",
       "Clean, rule-bound workflows automate fast. The best wedges are non-deterministic, high-stakes and frequent decisions where the product learns from outputs and outcomes, and knowledge is generated inside the product during use, not hand-coded per customer."),
      ("pCrossCustomer", "From one account to a market",
       "Loops inside one account keep that account; patterns across customers, anonymized, build a market moat. A context store can be moved, so usage and data loops remain the most durable advantage. Foundation labs are constrained by access to gated operational data, not by reasoning."),
      ("pTrust", "Earned trust over raw distribution",
       "OpenEvidence reaches nearly a million US clinicians by grounding answers in cited, peer-reviewed literature; an accountable vendor is, in Benedict Evans' phrase, a throat to choke. Incumbents do not win by default, but in commoditized categories they often do: Microsoft and Epic took 68 percent of new medical-scribe spending this year. Startups must win upstream of incumbents and capture the write path.")]),
    ("secFlywheel", "The new Vertical AI flywheel",
     "Euclid's earlier Authoring Layer, which captures the write path, is the foundation of a new intelligent system of record that many call a System of Action. In the updated flywheel a large language model feeds domain expertise, which lands a wedge where judgment calls are dense and costly; outcomes become knowledge that improves the product and builds trust, which drives expansion into more workflows. Knowledge compounds where static data gravity and lock-in used to, and a headless system of record sits underneath as portable plumbing.",
     [("pChanges", "Three changes from the 2025 flywheel",
       "The wedge narrows to high-judgment work; customer learnings become compounding knowledge, durable because the product's output moves the outcome; and expansion compounds through knowledge, not lock-in."),
      ("pElise", "Building on top of the record",
       "EliseAI built on entrenched property-management systems rather than replacing them; it powers about one in six US apartment units and has passed 200 million dollars in annual recurring revenue. When it launched Apollo, RealPage blocked new API integrations, then reversed days later.")]),
    ("secCastle", "Leave room for a moat",
     "The motte-and-bailey castle returns: the core wedge is the castle on the hill and new modules are the walled village. Static barriers get drained, so the moat has to be replenished while the business runs. Nothing matters before product-market fit, and speed is non-negotiable, but durability should start as a falsifiable, living hypothesis from day one.",
     []),
]

# key examples in the abstract, each linked to the part of the page that shows it (HTML hero and Markdown synopsis)
DECK_LINKS = [
    ("static moats draining", "moats"),
    ("live context", "context-and-knowledge"),
    ("knowledge that compounds from outcomes", "ledger"),
    ("a semantic layer", "v-data"),
    ("records are read where they live", "query-2"),
    ("dated, linked rules that every session loads", "ledger"),
    ("grew from 105 rules in July to 319 in November 2026", "rule-growth"),
    ("building the URIBurner weblog with the Beyond LLM Wiki pattern", "lg-weblog"),
    ("Seven live queries", "live"),
    ("records from different sources answering to one ontology class", "query-1"),
    ("one account gathered by hyperlink", "query-3"),
    ("AI recommendations beside human overrides", "query-4"),
    ("a metric's meaning held as data", "query-5"),
    ("assets reused across workflows", "query-6"),
    ("generated models aligned with shared vocabularies", "query-7"),
    ("what is not built or not demonstrated here", "not-built"),
]

# one headline figure per article section, taken from the article's own text (shown as the section's big number)
SECTION_STATS = {
    "secOpening": ("3–4 months to about 1", "Time to move a customer off ServiceTitan, per Podium's CEO; one large customer moved in three days."),
    "secStaticDynamic": ("2 strengthened", "Usage and data loops, and brand and trust: the two moats that cannot be exported to a CSV file."),
    "secErosion": ("A year to a quarter", "What a head start now buys, now that agents compress build time."),
    "secContext": ("68%", "Share of new medical-scribe spending won by Microsoft and Epic this year, as cited by Euclid."),
    "secFlywheel": ("1 in 6", "US apartment units powered by EliseAI, built on top of entrenched record systems."),
    "secCastle": ("Day 1", "When durability should start: as a falsifiable, living hypothesis."),
}

# the answer to the brief: what a System of Action needs to capture value, and which part of VOICE supplies it
THESIS = [
    ("thLiveContext", "Live context", "VOICE", "A semantic layer of ontologies over loosely coupled data spaces, read at query time, so an agent sees every record of an account without a stale copy.", "voice", ["q1", "q2", "q3"]),
    ("thKnowledge", "Compounding knowledge", "LOAM", "Dated, linked rules learned from outcomes and loaded before every action, so each review improves the next output.", "ledger", ["q4", "q5"]),
    ("thAction", "Action on the write path", "OPAL", "Agents that decide and write through MCP, OpenAPI and A2A, reusing skills and shared definitions across workflows.", "flywheel", ["q6", "q7"]),
]

# Euclid's five-step playbook, as the article closes
PLAYBOOK = [
    ("pb1", "Wedge", "Use domain expertise to land where judgment occurs, at or upstream of unstructured work."),
    ("pb2", "Usage and data loops", "Tie outputs to real-world outcomes that sharpen the product and earn operational trust."),
    ("pb3", "Trust earns expansion", "Use trust and compounding knowledge to expand into adjacent workflows."),
    ("pb4", "Compounding learning loops", "Use patterns across customers in a vertical to build a market moat."),
    ("pb5", "Graduate into a System of Action", "Sit above a headless system of record and defend the write path and the learning loop, not platform lock-in."),
]

# The six moats the article names, with its direction
MOATS = [
    ("moatLoops", "Usage and data loops", "strengthened", "dynamic", "Cannot be exported to a CSV file; rests on capturing live context and human judgment as it happens. Grows to carry the load at scale."),
    ("moatTrust", "Brand and trust", "strengthened", "dynamic", "Depends on earning buyers' trust; grows to carry the load at scale."),
    ("moatRegulatory", "Regulatory", "mixed", "static and dynamic", "Licenses are static; ongoing compliance is dynamic and action-based."),
    ("moatExpertise", "Domain expertise", "mixed", "static and dynamic", "Founding-team knowledge is static; a forward-deployed link between accounts and product is dynamic. Carries more of the early stage than in 2025."),
    ("moatSpeed", "Speed", "weakened", "static", "Now table stakes: a head start that bought a year buys a quarter. Fades faster at inception."),
    ("moatLockIn", "Platform lock-in and data gravity", "weakened", "static", "Switching costs are eroding and archival data held up less well than expected; both compress sharply at scale."),
]

# ── The VOICE and LOAM side (containment: memory, agent, skills, tools; data spaces outside) ──
MESH = [
    ("secVoice", "Context from VOICE, knowledge in LOAM",
     "Euclid's split between context and knowledge maps onto the two parts of the stack. VOICE, the Virtuoso Open Interoperable Context Engine, gives an agent live context through a semantic layer: ontologies, generated from each source and aligned with shared vocabularies such as schema.org, FOAF and DBpedia, laid over loosely coupled data spaces. It reaches those data spaces where they are, at query time, so there is no snapshot to go stale, and records from different systems answer to the same terms. LOAM, Linked Open Agent Memory, is the memory VOICE comprises: it holds knowledge, the reusable rules that say what a term means, which source to trust and how a task is done, and it grows each time an outcome corrects an output.",
     [("vLoam", "Memory: LOAM keeps knowledge as linked rules",
       "LOAM stores standing instructions as numbered how-to steps, detail rules as how-to files and each session as a record, all RDF in files and Virtuoso named graphs, loaded by every agent before it acts. The public repository on GitHub held 319 steps on 20 November 2026, up from 105 on 1 July; the working copy holds 375 on 3 December. It is in daily use: every collection on the URIBurner weblog is built under its rules."),
      ("vAgent", "Agent: OPAL acts on the write path",
       "OPAL, installed into Virtuoso as a VAD package, integrates large language models and exposes actions through an MCP server, OpenAPI functions and an A2A Agent Card, so the agent that decides is the agent that writes (documented by OpenLink)."),
      ("vSkills", "Skills: procedures as contracts",
       "The ai-agent-skills repository holds 43 committed skills on 3 December 2026. Each is a SKILL.md contract with validators, so a procedure that worked for one task is reused, unchanged, by the next."),
      ("vData", "Data spaces under a semantic layer: the headless system of record",
       "Databases, knowledge bases, filesystems and APIs stay outside memory, loosely coupled and in place. Over them VOICE lays a semantic layer: an ontology generated for each source, its classes and properties aligned with shared vocabularies, so records from different systems answer to the same terms (Queries 1 and 7). Virtuoso RDF Views work over any ODBC- or JDBC-accessible DBMS, and each row's hyperlink acts as a cross-platform super-key, so a record system can be read by an agent without being migrated.")]),
    ("secFlywheelBuilt", "The flywheel, with VOICE and LOAM in each stage",
     "Each stage of Euclid's updated flywheel needs a mechanism. This is what VOICE and LOAM supply at each one, with the live query that shows it.",
     []),
    ("secPlaybook", "The playbook, step by step",
     "Euclid closes with five steps. Each row sets what the step asks for beside what VOICE and LOAM document or demonstrate, how the two relate, and the evidence behind it. Euclid does not mention VOICE or LOAM; the mapping is this collection's.",
     []),
    ("secLedger", "The loop, in LOAM's own record",
     "LOAM runs Euclid's outputs-and-outcomes loop on its own work. An agent delivers an output; the principal's review is the outcome; the correction is recorded as a dated rule that every later session loads before acting. The record is public, so the loop can be read rule by rule.",
     [("lgGrowth", "Rules accumulate, then settle",
       "Counted in the public repository's history on GitHub: 105 steps on 1 July 2026, 169 on 31 July, 262 on 26 August, 304 on 28 September, 317 on 13 October and 319 on 20 November. The working copy holds 375 on 3 December. Growth slows as fewer outputs need correcting."),
      ("lgWeblog", "LOAM at work: the URIBurner weblog",
       "The URIBurner weblog is built with the Beyond LLM Wiki pattern: an Agent Skill turns one source document at a time (a web article, an X post or video, a LinkedIn post, a CSV export) into RDF, uploads it over WebDAV, and the document's URL becomes the IRI of its named graph; a scheduler repeats this for the next source. Every run loads LOAM first, so each post is built under the rules learned so far, and reviews of the posts feed new rules back. The knowledge-factory meshup corrected on 21 November is one of its posts."),
      ("lgSingle", "One principal's loop, shared as a pattern",
       "Every rule here comes from one principal's reviews: a single-account loop in Euclid's terms. LOAM splits public rules (preferences.ttl and how-to files, shared on GitHub) from a local private overlay (preferences.private.ttl), so the general pattern can travel while account-specific detail stays home.")]),
    ("secLive", "Proof that runs on demo.openlinksw.com",
     "Each card shows a query, the rows it returned on 3 December 2026 and a link that runs it again without signing in, on demo.openlinksw.com. The tables behind Queries 3 to 6 are a synthetic bank built for an earlier collection; Queries 1 and 7 read Northwind sample data held in Virtuoso tables and CSV files and the demo models' ontologies, and Query 2 reads Databricks' bakehouse sample tables.",
     [("lHeadless", "Records stay where they are",
       "Queries 1 and 2 read records in place: people from CSV files and from Virtuoso tables under one shared class, and the top customers by lifetime value from a Databricks table, each a hyperlink. Nothing was migrated."),
      ("lAccount", "One account, every record",
       "Query 3 gathers one customer's three accounts and three interactions by following hyperlinks, the context an agent needs before it acts."),
      ("lOutcomes", "Outputs beside outcomes",
       "Query 4 sets AI recommendations beside human overrides for two underwriting use cases: 4 recommendations and 2 overrides for mortgages, 4 and 1 for business loans. The override is the outcome signal Euclid says a learning loop needs."),
      ("lKnowledge", "What a metric means",
       "Query 5 returns four product-line definitions of income, each linked to one shared concept: the kind of knowledge Harrison Chase describes, held as data an agent can read."),
      ("lTravel", "Knowledge that travels across workflows",
       "Query 6 counts how many use cases reuse each AI asset: three assets serve four use cases each. Query 7 shows generated classes from several demo models aligned with shared vocabularies, such as a loan application and a marketing decision both declared schema.org actions.")]),
    ("secNotBuilt", "What is not built or not demonstrated here",
     "These points are outside what this collection built or ran.",
     [("nbVertical", "No customer outcome loop was measured",
       "The bank tables are synthetic, with eight applications. No live vertical deployment, outcome rate or accuracy change over time is shown."),
      ("nbCross", "No cross-customer loop",
       "LOAM's record is one principal's. Pooling anonymized patterns across many customers, Euclid's market moat, is not demonstrated."),
      ("nbWrite", "No write back into a record system",
       "The queries read records in place. An agent writing a decision back into Databricks or another source over ODBC was not run here."),
      ("nbMigration", "No migration was timed",
       "Euclid's figures on switching time come from Podium and ServiceNow. No migration, with or without RDF Views, was timed here."),
      ("nbEconomics", "No economics",
       "Margins, prices and revenue are outside this collection; nothing here measures value captured in money.")]),
]

# Euclid's flywheel stages, each with the VOICE and LOAM mechanism and the queries that show it
FLYWHEEL = [
    ("fwLlm", "Large language model", "The model is a commodity input: OPAL integrates the model chosen for the task, and LOAM rules can route a task to a model by capability and cost.", []),
    ("fwExpertise", "Domain expertise", "Expertise is written down once as LOAM rules and skill contracts, with dates and sources, so it does not live only in a founder's head.", []),
    ("fwWedge", "Wedge where judgment is dense", "OPAL agents work where the decision is made, reading live context through VOICE over the systems that already hold the records.", ["q3"]),
    ("fwOutcomes", "Outcomes into knowledge", "Outputs and outcomes sit side by side as linked records, and a correction becomes a dated LOAM rule that every later session loads.", ["q4"]),
    ("fwTrust", "Earned trust", "Every statement keeps its provenance, every entity is a hyperlink to its description, and access is governed by attribute-based rules.", ["q5"]),
    ("fwExpansion", "Expansion into more workflows", "Assets, skills and shared definitions are reused across use cases instead of rebuilt.", ["q6", "q7"]),
    ("fwCompounds", "Knowledge compounds", "The rule count grows with use and its growth slows as fewer outputs need correcting; the record is public on GitHub.", []),
    ("fwHeadless", "Headless system of record", "A semantic layer of ontologies, aligned with shared vocabularies, sits over databases, knowledge bases, filesystems and APIs; RDF Views read records in place in Virtuoso tables, CSV files and Databricks, each row a hyperlink that works as a super-key across platforms.", ["q1", "q2"]),
]

# dated outputs, outcomes and the rules they produced (public how-to files on GitHub)
LEDGER = [
    ("ldTimeline", "2026-08-18", "A collection whose sections all rendered as the same flat card grid.",
     "The principal asked whether it was the best on offer, since it was part of a competition.",
     "Sections with a real order render as a numbered timeline.", "ordered-section-timeline.ttl"),
    ("ldCollapse", "2026-09-24", "A competition collection with the graph explorer and query workbench always open.",
     "Reviewed: collapsing them by default was declared a standing preference.",
     "The explorer and workbench are collapsible sections, closed by default.", "kg-explorer-sparql-workbench-collapse-by-default.ttl"),
    ("ldStory", "2026-10-03", "An editorial story page for a benchmark, built as a competition entry.",
     "Asked to record it as the template for future benchmark reports.",
     "Ten steps that define the story template: question, tension, evidence, insight, exploration.", "benchmark-report-story-template.ttl"),
    ("ldSerialization", "2026-11-05", "A sentence about RDF standards in a Snowflake comparison.",
     "Asked to enhance it so the default format is clear and the alternatives are named.",
     "Turtle is stated as the default notation, with other notations offered.", "rdf-serialization-default-clarification.ttl"),
    ("ldPlanning", "2026-11-21", "A meshup whose introduction repeated its own build plan.",
     "Corrected: the reader gets the substance, not the plan.",
     "Planning stays out of prose: no build plans or reading itineraries in the narrative.", "meshup-prompt-style.ttl"),
]
GROWTH = [("2026-07-01", 105), ("2026-07-31", 169), ("2026-08-26", 262), ("2026-09-28", 304), ("2026-10-13", 317), ("2026-11-20", 319)]
WORKING = ("2026-12-03", 375)

# key, name, description, relation, evidence tier, (Euclid stance, text), (VOICE and LOAM stance, text), live-query refs
DIMS = [
    ("dimWedge", "Landing the wedge", "Where the product enters and what it needs to act there.", "complementary",
     "Stated in the Euclid article; demonstrated on demo.openlinksw.com (Query 3); OPAL documented by OpenLink.",
     ("Land where judgment is dense", "Use domain expertise to enter at or upstream of unstructured, high-stakes, frequent decisions."),
     ("Live context at the point of decision", "OPAL agents act where the decision is made and read every record of the account through VOICE, by hyperlink, at query time."), ["q3"]),
    ("dimLoop", "Tying outputs to outcomes", "How results flow back into the product.", "complementary",
     "Stated in the Euclid article; demonstrated on demo.openlinksw.com (Query 4); LOAM's loop recorded in its public repository.",
     ("Tie outputs to outcomes", "Learn from what happened after the output, such as a claim approved or denied and why."),
     ("Outcomes as linked records; corrections as rules", "Recommendations and overrides are linked records an agent can query; in LOAM each correction becomes a dated rule."), ["q4"]),
    ("dimKnowledge", "Context and knowledge", "Keeping task context apart from reusable understanding.", "both address",
     "Stated in the Euclid article (after Harrison Chase); demonstrated on demo.openlinksw.com (Query 5); LOAM counted in its repository.",
     ("Context is live; knowledge is reusable", "Context has a half-life; knowledge says what a metric means, which source to trust and how to handle a case."),
     ("VOICE for context, LOAM for knowledge", "VOICE reads data spaces live; LOAM holds the rules; shared concepts hold what a term means across product lines."), ["q5"]),
    ("dimTrust", "Earning trust", "What makes a vendor or an agent accountable.", "complementary",
     "Stated in the Euclid article; documented by OpenLink; hyperlinked results demonstrated on demo.openlinksw.com (Queries 1 to 7).",
     ("Grounded, cited, accountable", "OpenEvidence earns trust by citing peer-reviewed sources; an accountable vendor is a throat to choke."),
     ("Provenance, identity and access rules", "Every result is a hyperlink to its description; statements carry provenance; agents can hold verifiable WebID identities; attribute-based rules govern access."), ["q1", "q2", "q3", "q4", "q5", "q6", "q7"]),
    ("dimExpansion", "Expanding into adjacent workflows", "How a product reaches the next workflow.", "complementary",
     "Stated in the Euclid article; demonstrated on demo.openlinksw.com (Query 6).",
     ("Trust and knowledge earn expansion", "Trust and compounding knowledge, not lock-in, carry the product into adjacent workflows."),
     ("Reuse instead of rebuild", "AI assets, skills and shared definitions serve several use cases; three assets serve four use cases each in the demo."), ["q6"]),
    ("dimCross", "Learning across customers", "How patterns from many accounts become an advantage.", "complementary",
     "Stated in the Euclid article; demonstrated on demo.openlinksw.com (Query 7); a pooled cross-customer loop is not built here.",
     ("Anonymized patterns across a vertical", "Cross-customer patterns build a market moat that single-account loops cannot."),
     ("Shared vocabularies; public and private rules", "Models align to shared vocabularies so patterns compare across sources; LOAM keeps public rules apart from a private overlay."), ["q7"]),
    ("dimRecord", "The system of record", "Where records live and how the product reaches them.", "both address",
     "Stated in the Euclid article; demonstrated on demo.openlinksw.com (Queries 1, 2 and 7).",
     ("Headless, as portable plumbing", "Records sink down the stack; Salesforce exposes them as APIs, MCP tools and command-line tools."),
     ("A semantic layer over records read in place", "Ontologies generated per source and aligned with shared vocabularies sit over databases, knowledge bases, filesystems and APIs; RDF Views over any ODBC- or JDBC-accessible DBMS expose rows as hyperlinked entities without moving them."), ["q1", "q2", "q7"]),
    ("dimWritePath", "The write path", "Who captures the record as work happens.", "complementary",
     "Stated in the Euclid article; documented by OpenLink; a write back into a record system is not run here.",
     ("Capture the write path upstream", "Startups win upstream of incumbents, where the authoring happens."),
     ("Actions exposed to agents", "OPAL exposes actions through MCP, OpenAPI and A2A; skills write their outputs as RDF named graphs."), []),
    ("dimPortability", "Portability of memory", "What happens when a context store moves.", "both address",
     "Stated in the Euclid article; LOAM files are public on GitHub.",
     ("A context store can be moved", "Moving the store does not move the loop, so usage and data loops stay the durable advantage."),
     ("Memory in open formats", "LOAM is RDF in files and named graphs, versioned in Git, readable by any RDF tool; what it keeps is the loop that writes it."), []),
    ("dimSpeed", "Speed and lead time", "How much a head start is worth.", "both address",
     "Stated in the Euclid article; skills counted in the repository.",
     ("A lead is rented time", "Speed is table stakes; a year's head start now buys a quarter."),
     ("Procedures reused as contracts", "Skills turn a working procedure into a contract the next task reuses, so what one task worked out is not rebuilt by the next."), []),
]

FAQ = [
    ("What does Euclid's article argue?", "That static moats (speed, interfaces, lock-in) are draining as agents copy and migrate, and that durable Vertical AI value now comes from usage and data loops and earned trust."),
    ("What is a System of Action?", "In Euclid's flywheel, an intelligent system of record that captures the write path and learns from outcomes, sitting above a headless system of record."),
    ("What is VOICE?", "OpenLink's Virtuoso Open Interoperable Context Engine: memory, an agent surface, skills and tools, over a semantic layer of ontologies laid on loosely coupled databases, knowledge bases, filesystems and APIs."),
    ("Where is LOAM used today?", "Building the URIBurner weblog with the Beyond LLM Wiki pattern: each post is generated from one source document under LOAM's rules, and reviews of posts become new rules."),
    ("What is LOAM?", "Linked Open Agent Memory, the memory of VOICE: standing rules, how-to files and session records in RDF that every agent loads before it acts."),
    ("How do VOICE and LOAM map to context and knowledge?", "VOICE reads live context from data spaces at query time; LOAM holds knowledge, the reusable rules that say what terms mean and how tasks are done."),
    ("How is a headless system of record reached?", "Through Virtuoso RDF Views over any ODBC- or JDBC-accessible DBMS; Queries 1 and 2 read Virtuoso tables, CSV files and Databricks in place."),
    ("Where is the outputs-and-outcomes loop shown?", "Query 4 sets AI recommendations beside human overrides, and LOAM's public record shows corrections becoming dated rules."),
    ("Does knowledge really compound in LOAM?", "Its public rule count rose from 105 on 1 July to 319 on 20 November 2026, with growth slowing as fewer outputs needed correcting."),
    ("Can I run the queries myself?", "Yes; all seven run on the public demo.openlinksw.com SPARQL endpoint without signing in."),
    ("Is the bank in Queries 3 to 6 real?", "No; it is a synthetic bank with invented rows, built for an earlier collection to show the mechanisms."),
    ("If LOAM is portable, where is the moat?", "Euclid's answer applies: a context store can be moved, but the loop that keeps writing it cannot, so durability rests on the loop."),
    ("What does this collection not show?", "A measured customer outcome loop, a cross-customer loop, a write back into a record system, a timed migration, and any economics."),
]

GLOSSARY = [
    (":termStaticMoat", "Static moat", "A barrier that holds without ongoing work, such as a feature lead, an interface or a well-structured database; Euclid finds these weakened."),
    (":termDynamicMoat", "Dynamic moat", "A barrier renewed by use, such as product loops that power data advantages, and network effects; Euclid finds these strengthened."),
    (":termSystemOfAction", "System of Action", "An intelligent system of record that captures the write path and learns from outcomes, above a headless system of record."),
    (":termHeadlessRecord", "Headless system of record", "A record system whose data, workflows and permissions are reached through APIs and tools rather than its own interface."),
    (":termWritePath", "Write path", "Where records are authored as work happens; Euclid's Authoring Layer captures it."),
    (":termUsageLoop", "Usage and data loop", "A loop in which the product's outputs and their outcomes improve the next output."),
    (":termContext", "Context", "What an agent has available while doing a task; live, with a half-life."),
    (":termKnowledge", "Knowledge", "The reusable understanding that lets an agent do a task correctly: what a metric means, which source to trust, how to handle a case."),
    (":termOutcome", "Outcome", "What happened after an output, such as a payer's decision on a claim or a human override of a recommendation."),
    (":termSemanticLayer", "Semantic layer", "Ontologies, generated from each source and aligned with shared vocabularies, laid over loosely coupled data spaces so records from different systems answer to the same terms."),
    (":termBeyondLlmWiki", "Beyond LLM Wiki pattern", "Growing a knowledge graph one source document at a time: a skill turns each source into RDF, uploads it, and its URL names the graph; a scheduler repeats the step."),
    (":termRdfView", "RDF View", "A Virtuoso mapping that presents rows of any ODBC- or JDBC-accessible DBMS as hyperlinked entities, queried in place."),
    (":termSuperKey", "Hyperlink super-key", "A hyperlink that names a record and resolves to its description, so the same record can be joined across platforms."),
    (":termAbac", "Attribute-based access control", "Access rules evaluated on attributes of the user, the resource and the request; Virtuoso uses them for folders and graphs."),
    ("<" + LOAM + ">", None, None),
    ("<" + VOICE + ">", None, None),
]

HOWTO = [
    ("Leave the records where they are", "Attach the record systems (any ODBC- or JDBC-accessible DBMS, CSV files, APIs) to Virtuoso and publish RDF Views, so every row is a hyperlink."),
    ("Align with shared vocabularies", "Map generated classes to schema.org, FOAF or DBpedia classes, so patterns compare across sources and customers."),
    ("Load the knowledge before acting", "Have every agent load LOAM: standing rules, how-to files and recent sessions, before it reads a record or writes a result."),
    ("Wedge where judgment happens", "Put an OPAL agent at a dense, costly decision, reading the account's records through VOICE at query time."),
    ("Record outputs beside outcomes", "Write each recommendation and its outcome (approval, denial, override) as linked records the next query can read."),
    ("Turn corrections into rules", "When a review corrects an output, record a dated LOAM rule with its source, so the next session acts on it."),
    ("Reuse before rebuilding", "Package working procedures as skills and shared definitions, and reuse them in adjacent workflows."),
    ("Keep the trust surface open", "Give agents verifiable identities, keep provenance on every statement and govern access with attribute-based rules."),
]

LIVE = [  # key, title, description, run file, sql name (None), app example (None)
    ("q1", "SPARQL", "One shared class, records from two sources",
     "Counts people from CSV files and from Virtuoso SQL tables in one answer, by following each generated class up to foaf:Person.",
     "q1-records-across-systems.json", None, None),
    ("q2", "SPARQL", "Customers of a Databricks table, read in place",
     "Ranks the ten customers with the highest lifetime value in Databricks' bakehouse sample data, attached to Virtuoso and read through an R2RML-mapped RDF View.",
     "q2-databricks-in-place.json", None, None),
    ("q3", "SPARQL", "One account, every record",
     "Lists the accounts and interactions of one customer of the synthetic bank, each joined by hyperlink rather than copied.",
     "q3-one-account.json", None, None),
    ("q4", "SPARQL", "AI recommendations beside human overrides",
     "Counts the loan applications each underwriting assistant assessed and how many a human overrode.",
     "q4-outputs-outcomes.json", None, None),
    ("q5", "SPARQL", "What 'income' means, line by line",
     "Lists four product-line definitions of income, each linked to the one shared concept 'Customer income'.",
     "q5-metric-meaning.json", None, None),
    ("q6", "SPARQL", "How far each AI asset travels",
     "Counts the use cases that reuse each AI asset, with the form of capital each asset represents.",
     "q6-knowledge-travels.json", None, None),
    ("q7", "SPARQL", "Generated models aligned with shared vocabularies",
     "Lists classes generated from demo databases that are declared subclasses of shared classes from schema.org, DBpedia and others.",
     "q7-shared-vocabulary.json", None, None),
]


def run_date(key):
    return RUN_DAY


LANG_IRI = {"SPARQL": "dbr:SPARQL"}


def run_url(text):
    return "%s?default-graph-uri=&query=%s&format=%s&timeout=0" % (DEMO, up.quote(text, safe=""), up.quote("text/html", safe=""))


def run_info(key, lang, runfile, sqlname, appex):
    """returns (query text, rows, ms, run url, app url)"""
    d = json.load(open(RUNS / runfile))
    q = beautify(d["query"])  # shown, copied and run text are the same (Step 387, code-sample-coloring step 5)
    return q, d["result"]["rows"], d["result"].get("ms"), run_url(q), None


def query_block(i, key, name, desc, text):
    text = beautify(text)
    url = "%s?default-graph-uri=&query=%s&format=%s&timeout=0" % (ENDPOINT, up.quote(text, safe=""), up.quote("text/x-html+tr", safe=""))
    return """
:%s a schema:SoftwareSourceCode ;
    schema:name %s ;
    schema:description %s ;
    rdfs:comment %s ;
    schema:programmingLanguage "SPARQL"@en ;
    schema:codeSampleType "full"@en ;
    schema:position %d ;
    schema:text %s ;
    schema:target <%s> ;
    schema:isPartOf :secQueries ;
    schema:potentialAction :%sRun .

:%sRun a schema:SearchAction ;
    schema:name %s ;
    schema:target [ a schema:EntryPoint ; schema:urlTemplate "%s" ] .
""" % (key, lit(name), lit(desc), lit(desc + " Runs once the companion Turtle is loaded at its DAV graph IRI."), i,
       '"""' + text + '"""', ENDPOINT, key, key, lit("Run '%s' live on URIBurner" % name), url)


QUERIES = [
    ("qPlaybook", "Query A: the playbook, step by step",
     "Lists each playbook dimension with the relation between Euclid's step and the VOICE and LOAM mechanism, and each side's stance.",
     """PREFIX schema: <http://schema.org/>
PREFIX cdx: <https://linkeddata.uriburner.com/DAV/demos/daas/ontology-terms#>
SELECT ?dimensionIri ?dimension ?relation ?subjectIri ?subject ?stance
FROM <%s>
WHERE {
  ?dimensionIri a cdx:ComparisonDimension ; schema:name ?dimension ; cdx:hasRelation ?relation .
  ?positionIri cdx:ofDimension ?dimensionIri ; cdx:ofSubject ?subjectIri ; cdx:stance ?stance .
  ?subjectIri schema:name ?subject .
}
ORDER BY ?dimension ?subject""" % GRAPH),
    ("qMoats", "Query B: the six moats and their direction",
     "Lists the moats the article names with its verdict and whether each is static or dynamic.",
     """PREFIX schema: <http://schema.org/>
SELECT ?moatIri ?moat ?direction ?kind
FROM <%s>
WHERE {
  ?moatIri a schema:DefinedTerm ; schema:inDefinedTermSet ?set ; schema:name ?moat ;
           schema:additionalType ?kind ; schema:termCode ?direction .
  ?set schema:name "Moats named in the article"@en .
}
ORDER BY ?direction ?moat""" % GRAPH),
    ("qFlywheel", "Query C: the flywheel and its mechanisms",
     "Lists each flywheel stage in order with the VOICE and LOAM mechanism recorded for it.",
     """PREFIX schema: <http://schema.org/>
SELECT ?stageIri ?stage ?mechanism
FROM <%s>
WHERE {
  ?list schema:name "Euclid's flywheel with VOICE and LOAM mechanisms"@en ; schema:itemListElement ?stageIri .
  ?stageIri schema:name ?stage ; schema:description ?mechanism ; schema:position ?pos .
}
ORDER BY ?pos""" % GRAPH),
    ("qLedger", "Query D: outputs, outcomes and the rules they produced",
     "Lists LOAM's dated corrections: the output, the outcome of its review and the rule it produced.",
     """PREFIX schema: <http://schema.org/>
SELECT ?entryIri ?date ?output ?outcome ?rule ?howtoFile
FROM <%s>
WHERE {
  ?entryIri a schema:AssessAction ; schema:startTime ?date ; schema:object ?o ; schema:result ?r ; schema:description ?outcome .
  ?o schema:description ?output .
  ?r schema:name ?rule ; schema:url ?howtoFile .
}
ORDER BY ?date""" % GRAPH),
    ("qFaq", "Query E: questions and answers",
     "Lists each FAQ question with its accepted answer.",
     """PREFIX schema: <http://schema.org/>
SELECT ?questionIri ?question ?answer
FROM <%s>
WHERE {
  ?questionIri a schema:Question ; schema:name ?question ; schema:acceptedAnswer ?a .
  ?a schema:text ?answer .
}
ORDER BY ?question""" % GRAPH),
]

PEOPLE = [("personEricRea", "Eric Rea", "CEO of Podium, quoted on migration times off ServiceTitan."),
          ("personDaveYuan", "Dave Yuan", "Tidemark founder; author of the Account Gravity and System of Action essays the article cites."),
          ("personEvanArmstrong", "Evan Armstrong", "Writer at The Leverage; argues traditional SaaS bundled interfaces and databases that coding agents commoditize."),
          ("personJayAllardyce", "Jay Allardyce", "Chief product officer at Octave, quoted on the context problem of industrial AI."),
          ("personHarrisonChase", "Harrison Chase", "LangChain co-founder whose split between context and knowledge the article adopts."),
          ("personBenedictEvans", "Benedict Evans", "Analyst quoted on the accountable vendor as a throat to choke."),
          ("personJenniferSmith", "Jennifer Smith", "Author of a test, cited by the article, in which an internal wiki layered on workflow recordings hurt accuracy.")]

CITED = [
    (":citeSaastr", "ServiceTitan just shut off Podium's integration for 1,000 shared customers", "https://www.saastr.com/servicetitan-just-shut-off-podiums-integration-for-1000-shared-customers-agents-turned-a-9-year-partner-into-a-direct-competitor/", "SaaStr report on the ServiceTitan and Podium split."),
    (":citeLeverage", "Don't die a point solution", "https://www.gettheleverage.com/p/dont-die-a-point-solution", "The Leverage, with Podium's CEO interview and Evan Armstrong's argument."),
    (":citeWheresMyMoat", "Dude, Where's My Moat?", "https://insights.euclid.vc/p/dude-wheres-my-moat", "Euclid's July 2025 essay mapping fourteen moats for Vertical AI."),
    (":citeAccountGravity", "What customers want: account gravity", "https://tidemarkcap.com/system-of-action/what-customers-want-account-gravity/", "Dave Yuan's essay on interdependent moats."),
    (":citeDataGravity", "What customers want: data gravity", "https://tidemarkcap.com/system-of-action/what-customers-want-data-gravity/", "Dave Yuan on outputs and outcomes."),
    (":citeSystemOfAction", "The System of Action", "https://tidemarkcap.com/system-of-action/", "Tidemark's series on the System of Action."),
    (":citeHeadless360", "Salesforce launches Headless 360", "https://www.cio.com/article/4159536/salesforce-launches-headless-360-to-support-agent-first-enterprise-workflows.html", "CIO report on Salesforce exposing data, workflows and permissions to agents."),
    (":citeSoftwareDead", "Software Is Dead, Long Live Software", "https://insights.euclid.vc/p/software-is-dead-long-live-software", "Euclid on systems of record pushed down the stack."),
    (":citePlaybooks", "Emerging Playbooks in Vertical AI", "https://insights.euclid.vc/p/emerging-playbooks-in-vertical-ai", "Euclid's essay introducing the Authoring Layer."),
    (":citeChase", "Harrison Chase on context and knowledge", "https://x.com/hwchase17/status/2124181216719151585", "The post defining context and knowledge that the article adopts."),
    (":citeMenlo", "2026: The State of AI in Healthcare", "https://menlovc.com/perspective/2026-the-state-of-ai-in-healthcare/", "Menlo Ventures report behind the 68 percent medical-scribe figure."),
    (":citeContextClutter", "The context layer has a clutter problem", "https://www.linkedin.com/pulse/context-layer-has-clutter-problem-jennifer-smith-5e88c/", "Jennifer Smith's test of layered context."),
]

P = []
P.append("""@prefix : <@SRC@#> .
@prefix schema: <http://schema.org/> .
@prefix owl: <http://www.w3.org/2002/07/owl#> .
@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .
@prefix prov: <http://www.w3.org/ns/prov#> .
@prefix skos: <http://www.w3.org/2004/02/skos/core#> .
@prefix cdx: <https://linkeddata.uriburner.com/DAV/demos/daas/ontology-terms#> .
@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .

<> a schema:CreativeWork ;
    schema:about :meshup ;
    schema:name "Who Moved the Moat? Systems of Action with VOICE and LOAM: RDF Companion"@en ;
    schema:description "RDF-Turtle companion for notes on Euclid's 'Dude, Who Moved My Moat?' (The Verticalist, 3 December 2026), read with VOICE and LOAM. The article's sections, moats, flywheel and playbook are modeled as its own statements; VOICE and LOAM statements carry an evidence tier; LOAM's dated corrections and rule counts come from its public repository; seven live queries on demo.openlinksw.com carry the rows they returned."@en ;
    schema:inLanguage "en"@en ;
    schema:author <@KS@> ;
    schema:dateCreated "@NOW@"^^xsd:dateTime ;
    schema:dateModified "@NOW@"^^xsd:dateTime ;
    schema:isBasedOn <@SRC@> ;
    prov:wasGeneratedBy <@KGG@> .

:meshup a schema:Article ;
    schema:name "Who Moved the Moat? Systems of Action with VOICE and LOAM"@en ;
    schema:headline "Who Moved the Moat? Systems of Action with VOICE and LOAM"@en ;
    schema:author <@KS@> ;
    schema:datePublished "2026-12-03"^^xsd:date ;
    schema:inLanguage "en"@en ;
    schema:genre "Meshup"@en ;
    schema:isBasedOn :sourceArticle ;
    schema:citation :sourceArticle ;
    schema:description "Notes on Euclid's revisit of its Vertical AI moats framework, with the mechanisms VOICE and LOAM supply for each stage of its flywheel and each step of its playbook: live context over records held in place, knowledge kept as linked rules, outputs beside outcomes, and reuse across workflows, shown by seven live queries and LOAM's own public record."@en ;
    schema:abstract \"\"\"<p>Euclid's revisit of its Vertical AI moats framework finds static moats draining: agents collapsed lead times and cut migrations from months to weeks, so the durable advantages are usage and data loops and earned trust, and the winners graduate into a System of Action above a headless system of record. That System of Action needs two things Euclid names: live context, and knowledge that compounds from outcomes. VOICE supplies the first through a semantic layer: ontologies, generated from each source and aligned with shared vocabularies, laid over loosely coupled data spaces (databases, knowledge bases, filesystems and APIs), so records are read where they live and each one is a hyperlink. LOAM supplies the second, keeping what an agent learns as dated, linked rules that every session loads; its public record grew from 105 rules in July to 319 in November 2026, and it is in daily use building the URIBurner weblog with the Beyond LLM Wiki pattern, one source document at a time. Seven live queries on demo.openlinksw.com show records from different sources answering to one ontology class, one account gathered by hyperlink, AI recommendations beside human overrides, a metric's meaning held as data, assets reused across workflows and generated models aligned with shared vocabularies. A closing section lists what is not built or not demonstrated here.</p>\"\"\"@en ;
    schema:about :sourceArticle, <@VOICE@>, <@LOAM@>, :termSystemOfAction ;
    schema:mentions dbr:Economic_moat, dbr:Vertical_market_software, dbr:Software_as_a_service, dbr:System_of_record, dbr:Switching_barriers, dbr:Vendor_lock-in, dbr:Network_effect, dbr:Brand, dbr:Domain_knowledge, dbr:Regulatory_compliance, dbr:Large_language_model, dbr:Model_Context_Protocol, dbr:Software_agent, dbr:Virtuoso_Universal_Server, dbr:Resource_Description_Framework, dbr:SPARQL, dbr:Schema.org, dbr:Open_Database_Connectivity, dbr:Databricks, dbr:Comma-separated_values, dbr:Knowledge_graph, dbr:Provenance, dbr:WebID, dbr:Git, dbr:Motte-and-bailey_castle ;
    schema:hasPart @PARTS@ ;
    prov:wasGeneratedBy <@KGG@>, <@RIS@> .

:meshupOntology a owl:Ontology ;
    schema:name "Meshup comparison vocabulary (reused)"@en ;
    schema:description "The comparison vocabulary of this collection. Position, ofDimension, ofSubject, stance, hasRelation and ComparisonDimension are the canonical corpus terms of the TBox alignment registry, bound with the cdx: prefix and not re-minted; the one term minted here records the evidence behind a dimension."@en ;
    schema:isPartOf :meshup ;
    owl:imports <https://linkeddata.uriburner.com/DAV/demos/daas/ontology-terms> .

:evidenceTier a owl:DatatypeProperty, owl:FunctionalProperty ;
    rdfs:label "evidence tier"@en ;
    skos:prefLabel "evidence tier"@en ;
    skos:definition "Which kind of evidence a dimension rests on: stated in the Euclid article, demonstrated on demo.openlinksw.com, recorded in LOAM's public repository, documented by OpenLink, or not built."@en ;
    rdfs:comment "schema:citation points at a source and does not grade it, so a datatype property is minted for the grade."@en ;
    rdfs:domain cdx:ComparisonDimension ;
    rdfs:range xsd:string ;
    rdfs:isDefinedBy :meshupOntology ;
    rdfs:seeAlso schema:citation .

:sourceArticle a schema:BlogPosting ;
    schema:headline "Dude, Who Moved My Moat?"@en ;
    schema:name "Dude, Who Moved My Moat?"@en ;
    schema:alternativeHeadline "Revisiting our Vertical AI moats framework, eighteen months later"@en ;
    schema:url <@SRC@> ;
    schema:datePublished "2026-12-03"^^xsd:date ;
    schema:inLanguage "en"@en ;
    schema:author :euclid ;
    schema:publisher :euclid ;
    schema:isPartOf :verticalist ;
    schema:description "Euclid re-scores its 2025 Vertical AI moats framework: static moats weakened as agents collapsed lead time and switching costs; usage and data loops and brand and trust strengthened; the updated flywheel turns outcomes into compounding knowledge and graduates into a System of Action above a headless system of record. No individual byline appears; the article is written as Euclid."@en ;
    schema:citation @CITED@ ;
    schema:about :termSystemOfAction, dbr:Economic_moat, dbr:Vertical_market_software ;
    schema:mentions dbr:ServiceTitan, dbr:Podium_(company), dbr:Salesforce, dbr:ServiceNow, dbr:Procore, dbr:Epic_Systems, dbr:Microsoft, dbr:LangChain, dbr:RealPage, dbr:Yardi_Systems, dbr:Menlo_Ventures, dbr:Clayton_Christensen, @PEOPLE@ .

:euclid a schema:Organization ;
    schema:name "Euclid"@en ;
    schema:alternateName "Euclid Venture Partners"@en ;
    schema:description "Venture firm that describes itself as the inception fund for Vertical AI; publisher of The Verticalist."@en ;
    schema:url <https://insights.euclid.vc/> .

:verticalist a schema:Periodical ;
    schema:name "The Verticalist"@en ;
    schema:description "Euclid's newsletter on Vertical AI, published on Substack."@en ;
    schema:publisher :euclid ;
    schema:url <https://insights.euclid.vc/> .

<@KS@> a schema:Person ;
    schema:name "Kingsley Uyi Idehen"@en ;
    schema:jobTitle "Founder and CEO of OpenLink Software"@en ;
    schema:description "Author of these notes and the principal whose reviews LOAM's rules record."@en ;
    schema:worksFor dbr:OpenLink_Software .
""")
for k, n, d in PEOPLE:
    P.append(emit(":" + k, ["schema:Person"], [("schema:name", n), ("schema:description", d)]))
for iri, n, u, d in CITED:
    P.append(emit(iri, ["schema:CreativeWork"], [("schema:name", n), ("schema:url", R("<%s>" % u)), ("schema:description", d)]))

PARTS_KEYS = ["thesis"] + [s[0] for s in SECTIONS] + ["moats", "euclidPlaybook"] + [m[0] for m in MESH] + ["howto", "faq", "glossary"]
for pos, (key, title, abstract, parts) in enumerate(SECTIONS, 1):
    P.append(emit(":" + key, ["schema:CreativeWork"], [
        ("schema:name", title), ("schema:position", R(str(pos))), ("schema:abstract", abstract),
        ("schema:isPartOf", R(":meshup")), ("schema:citation", R(":sourceArticle"))]
        + ([("schema:hasPart", R(refs(*[":" + p[0] for p in parts])))] if parts else [])))
    for j, (pk, pt, pd) in enumerate(parts, 1):
        P.append(emit(":" + pk, ["schema:CreativeWork"], [("schema:name", pt), ("schema:description", pd), ("schema:position", R(str(j))),
                                                          ("schema:isPartOf", R(":" + key))]))

CLAIMS = [
    ("claimLeaving", "secOpening", "Retention through improvement, not pain", "Customers stay less because leaving is painful and more because the product keeps improving to earn retention."),
    ("claimLeadTime", "secErosion", "A feature lead is rented time", "Agents compress build time so far that a head start buys a quarter or a few weeks, not a year."),
    ("claimContext", "secContext", "Industrial AI has a context problem", "Agents fail for want of live context, not for want of reasoning; a stale snapshot does not supply it."),
    ("claimLoops", "secContext", "Usage and data loops are the most durable advantage", "A context store can be moved; the loop that ties outputs to outcomes cannot, so it remains the most durable advantage."),
    ("claimSystemOfAction", "secFlywheel", "Graduate into a System of Action", "Defend the write path and the learning loop above a headless system of record, not platform lock-in."),
]
for k, parent, n, d in CLAIMS:
    P.append(emit(":" + k, ["schema:Claim"], [("schema:name", n), ("schema:description", d), ("schema:author", R(":euclid")),
                                              ("schema:isPartOf", R(":" + parent)), ("schema:about", R(":termSystemOfAction"))]))
for parent in sorted({c[1] for c in CLAIMS}):
    P.append("\n:%s schema:hasPart %s .\n" % (parent, ", ".join(":" + c[0] for c in CLAIMS if c[1] == parent)))

# the answer: three things a System of Action needs, and where VOICE supplies each
P.append(emit(":thesis", ["schema:ItemList"], [("schema:name", "What a System of Action needs to capture value"),
              ("schema:description", "Live context, compounding knowledge and action on the write path, above a headless system of record: the three needs Euclid's flywheel implies, each with the part of VOICE that supplies it and the live queries that show it."),
              ("schema:isPartOf", R(":meshup")), ("schema:about", R(":termSystemOfAction")),
              ("schema:itemListElement", R(refs(*[":" + t[0] for t in THESIS])))]))
_SUP = {"VOICE": "<@VOICE@>", "LOAM": "<@LOAM@>", "OPAL": ":opal"}
for j, (k, n, who, d, frag, qs) in enumerate(THESIS, 1):
    P.append(emit(":" + k, ["schema:ListItem"], [("schema:name", n), ("schema:description", d), ("schema:position", R(str(j))),
                                                ("schema:provider", R(_SUP[who])), ("schema:subjectOf", R(refs(*[":" + q for q in qs])))]))
for k, (fig, note) in SECTION_STATS.items():
    P.append("\n:%s schema:alternativeHeadline %s ;\n    schema:disambiguatingDescription %s .\n" % (k, lit(fig), lit(note)))

# moats as a defined term set
P.append(emit(":moats", ["schema:DefinedTermSet"], [("schema:name", "Moats named in the article"), ("schema:position", R(str(len(SECTIONS) + 1))),
              ("schema:description", "The six moats the article names with a direction. It says it re-scored fourteen and starts with seven core drivers, but its text names only these."),
              ("schema:isPartOf", R(":meshup")), ("schema:citation", R(":sourceArticle")), ("schema:hasDefinedTerm", R(refs(*[":" + m[0] for m in MOATS])))]))
for k, n, direction, kind, d in MOATS:
    P.append(emit(":" + k, ["schema:DefinedTerm"], [("schema:name", n), ("schema:termCode", direction), ("schema:additionalType", kind),
                                                   ("schema:description", d), ("schema:inDefinedTermSet", R(":moats"))]))
P.append(emit(":euclidPlaybook", ["schema:ItemList"], [("schema:name", "Euclid's five-step playbook"), ("schema:position", R(str(len(SECTIONS) + 2))),
              ("schema:description", "The five steps the article closes with."), ("schema:isPartOf", R(":meshup")), ("schema:citation", R(":sourceArticle")),
              ("schema:itemListElement", R(refs(*[":" + p[0] for p in PLAYBOOK])))]))
for j, (k, n, d) in enumerate(PLAYBOOK, 1):
    P.append(emit(":" + k, ["schema:ListItem"], [("schema:name", n), ("schema:description", d), ("schema:position", R(str(j)))]))

for j, (key, title, abstract, parts) in enumerate(MESH, len(SECTIONS) + 3):
    P.append(emit(":" + key, ["schema:CreativeWork"], [("schema:name", title), ("schema:position", R(str(j))), ("schema:abstract", abstract),
                                                       ("schema:isPartOf", R(":meshup")), ("schema:about", R("<@VOICE@>, <@LOAM@>"))]
                  + ([("schema:hasPart", R(refs(*[":" + p[0] for p in parts])))] if parts else [])))
    for k, (pk, pt, pd) in enumerate(parts, 1):
        P.append(emit(":" + pk, ["schema:CreativeWork"], [("schema:name", pt), ("schema:description", pd), ("schema:position", R(str(k))), ("schema:isPartOf", R(":" + key))]))

# flywheel
P.append("\n:secFlywheelBuilt schema:hasPart :flywheel .\n")
P.append(emit(":flywheel", ["schema:ItemList"], [("schema:name", "Euclid's flywheel with VOICE and LOAM mechanisms"), ("schema:position", R("1")),
                                                 ("schema:isPartOf", R(":secFlywheelBuilt")), ("schema:isBasedOn", R(":secFlywheel")),
                                                 ("schema:itemListElement", R(refs(*[":" + f[0] for f in FLYWHEEL])))]))
for j, (k, n, d, qs) in enumerate(FLYWHEEL, 1):
    P.append(emit(":" + k, ["schema:ListItem"], [("schema:name", n), ("schema:description", d), ("schema:position", R(str(j)))]
                  + ([("schema:subjectOf", R(refs(*[":" + q for q in qs])))] if qs else [])))

# ledger: outputs, outcomes and rules
P.append("\n:secLedger schema:hasPart %s, :ruleGrowth .\n" % ", ".join(":" + e[0] for e in LEDGER))
for j, (k, date, output, outcome, rule, f) in enumerate(LEDGER, 1):
    P.append(emit(":" + k, ["schema:AssessAction"], [("schema:name", "Review of %s" % date), ("schema:startTime", R('"%s"^^xsd:date' % date)),
                                                    ("schema:position", R(str(j))), ("schema:description", outcome), ("schema:agent", R("<@KS@>")),
                                                    ("schema:object", R(":%sOutput" % k)), ("schema:result", R(":%sRule" % k)), ("schema:isPartOf", R(":secLedger"))]))
    P.append(emit(":%sOutput" % k, ["schema:CreativeWork"], [("schema:name", "Output reviewed on %s" % date), ("schema:description", output)]))
    P.append(emit(":%sRule" % k, ["schema:HowTo"], [("schema:name", rule), ("schema:url", R("<%s%s>" % (HOWTO_GH, f))),
                                                   ("schema:isPartOf", R("<@LOAM@>")), ("schema:dateCreated", R('"%s"^^xsd:date' % date)),
                                                   ("schema:description", "LOAM how-to file %s, public on GitHub." % f)]))
P.append(emit(":ruleGrowth", ["schema:Dataset"], [("schema:name", "LOAM standing rules over time"),
              ("schema:description", "Number of schema:HowToStep entities in agent-rdf-memory/preferences.ttl at the last commit on main before each date, parsed with rdflib; the 3 December 2026 figure is the working copy, not yet published."),
              ("schema:isPartOf", R(":secLedger")), ("schema:isBasedOn", R("<%s>" % LOAM_GH)),
              ("schema:variableMeasured", "Standing rules (how-to steps)")]))
for j, (d, n) in enumerate(GROWTH + [WORKING], 1):
    P.append(emit(":growth%d" % j, ["schema:Observation"], [("schema:name", "LOAM rules on %s" % d), ("schema:observationDate", R('"%s"^^xsd:date' % d)),
                                                         ("schema:value", R(str(n))), ("schema:position", R(str(j))), ("schema:isPartOf", R(":ruleGrowth")),
                                                         ("schema:measurementTechnique", "working copy" if (d, n) == WORKING else "commit on main")]))

# the URIBurner weblog, built with the Beyond LLM Wiki pattern under LOAM's rules
P.append(emit("<%s>" % WEBLOG, ["schema:Blog"], [("schema:name", "URIBurner weblog"), ("schema:url", R("<%s>" % WEBLOG)),
              ("schema:description", "Weblog of RDF and HTML collections on URIBurner, each generated from a source document by skills under LOAM's rules and loaded as its own named graph."),
              ("schema:isBasedOn", R(":termBeyondLlmWiki")), ("schema:hasPart", R("<%s>, <%s>" % (POST_BLW, POST_KF)))]))
P.append(emit("<%s>" % POST_BLW, ["schema:BlogPosting"], [("schema:name", "Beyond LLM Wiki: build and query Knowledge Graphs progressively"), ("schema:url", R("<%s>" % POST_BLW)),
              ("schema:datePublished", R('"2026-11-10"^^xsd:date')), ("schema:isPartOf", R("<%s>" % WEBLOG)),
              ("schema:description", "URIBurner weblog post describing the Beyond LLM Wiki pattern.")]))
P.append(emit("<%s>" % POST_KF, ["schema:BlogPosting"], [("schema:name", "Knowledge Factory, Read Against VOICE"), ("schema:url", R("<%s>" % POST_KF)),
              ("schema:isPartOf", R("<%s>" % WEBLOG)), ("schema:description", "URIBurner weblog post whose 21 November 2026 review produced the planning-out-of-prose rule.")]))
P.append("\n:lgWeblog schema:about <%s> ; schema:citation <%s>, <%s> .\n:termBeyondLlmWiki schema:subjectOf <%s> .\n:ldPlanningOutput schema:isPartOf <%s> .\n<%s> prov:wasInfluencedBy <%s> .\n" % (WEBLOG, POST_BLW, POST_KF, POST_BLW, POST_KF, WEBLOG, LOAM))

# live queries
P.append("\n:secLive schema:hasPart %s .\n" % ", ".join(":" + q[0] for q in LIVE))
for i, (k, lang, name, desc, runfile, sqlname, appex) in enumerate(LIVE, 1):
    text, rows, ms, run, app = run_info(k, lang, runfile, sqlname, appex)
    text = beautify(text)
    props = [("schema:name", "Query %d: %s" % (i, name)), ("schema:description", desc), ("schema:position", R(str(i))),
             ("schema:programmingLanguage", R(LANG_IRI[lang])), ("schema:codeSampleType", "full"), ("schema:text", text),
             ("schema:size", R(str(len(rows)))), ("schema:target", R("<%s>" % DEMO)), ("schema:isPartOf", R(":secLive")),
             ("schema:dateModified", R('"%s"^^xsd:date' % run_date(k)[1])), ("schema:conditionsOfAccess", "Runs anonymously on the public demo.openlinksw.com SPARQL endpoint."),
             ("schema:url", R("<%s>" % run)), ("rdfs:comment", "Returned %d rows on %s." % (len(rows), run_date(k)[0]))]
    P.append(emit(":" + k, ["schema:SoftwareSourceCode"], props))

# dimensions
P.append("\n:secPlaybook schema:hasPart %s .\n" % ", ".join(":" + d[0] for d in DIMS))
for j, (k, name, desc, rel, tier, a, v, qs) in enumerate(DIMS, 1):
    P.append(emit(":" + k, ["cdx:ComparisonDimension", "schema:CreativeWork"], [
        ("schema:name", name), ("schema:description", desc), ("schema:position", R(str(j))), ("schema:isPartOf", R(":secPlaybook")),
        ("schema:citation", R(":sourceArticle")), ("cdx:hasRelation", rel), (":evidenceTier", tier)]
        + ([("schema:isBasedOn", R(refs(*[":" + q for q in qs])))] if qs else [])))
    P.append(emit(":pos_%s_a" % k, ["cdx:Position"], [("schema:name", "Euclid on " + name[0].lower() + name[1:]), ("schema:description", a[1]), ("schema:position", R(str(j))),
                                                      ("cdx:ofDimension", R(":" + k)), ("cdx:ofSubject", R(":sourceArticle")), ("cdx:stance", a[0])]))
    P.append(emit(":pos_%s_v" % k, ["cdx:Position"], [("schema:name", "VOICE and LOAM on " + name[0].lower() + name[1:]), ("schema:description", v[1]), ("schema:position", R(str(j))),
                                                      ("cdx:ofDimension", R(":" + k)), ("cdx:ofSubject", R("<@VOICE@>")), ("cdx:stance", v[0])]))

P.append("""
<@VOICE@> a schema:SoftwareApplication ;
    schema:name "VOICE"@en ;
    schema:alternateName "Virtuoso Open Interoperable Context Engine"@en ;
    schema:applicationCategory "Open interoperable context engine"@en ;
    schema:description "The Virtuoso Open Interoperable Context Engine. It comprises LOAM for memory, OPAL for the agent surface and the OpenLink Agent Skills with their tools, loosely coupled to data spaces (databases, knowledge bases, filesystems and APIs) that Virtuoso reaches over open standards."@en ;
    schema:url <https://www.openlinksw.com/voice/> ;
    schema:provider dbr:OpenLink_Software ;
    schema:hasPart <@LOAM@>, :opal, :openlinkAgentSkills, dbr:Virtuoso_Universal_Server .

<@LOAM@> a schema:SoftwareApplication ;
    schema:name "LOAM"@en ;
    schema:alternateName "Linked Open Agent Memory"@en ;
    schema:applicationCategory "Virtuoso module for agent memory"@en ;
    schema:description "Linked Open Agent Memory, the memory of VOICE: standing instructions as numbered how-to steps, detail rules as how-to files and session records, all RDF in files and Virtuoso named graphs, loaded by every agent through AGENTS.md and validated with SHACL shapes."@en ;
    schema:url <https://www.openlinksw.com/loam/> ;
    schema:isPartOf <@VOICE@> ;
    schema:isBasedOn <@ARM@> .

<@ARM@> a schema:SoftwareApplication ;
    schema:name "agent-rdf-memory skill"@en ;
    schema:url <https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/agent-rdf-memory> ;
    schema:description "The folder in the ai-agent-skills repository that defines LOAM's memory files, retrieval sequence, write rules and SHACL shapes."@en .

:opal a schema:SoftwareApplication ;
    schema:name "OPAL"@en ;
    schema:applicationCategory "Virtuoso module for the agent surface"@en ;
    schema:description "The VOICE module, installed into Virtuoso as a VAD package, that integrates large language models and adds an MCP server, OpenAPI functions and an A2A Agent Card."@en ;
    schema:isPartOf <@VOICE@> .

:openlinkAgentSkills a schema:Collection, schema:SoftwareSourceCode ;
    schema:name "OpenLink Agent Skills"@en ;
    schema:url <https://github.com/OpenLinkSoftware/ai-agent-skills> ;
    schema:description "The ai-agent-skills repository: 43 committed skills on 3 December 2026, each a folder with a SKILL.md contract, scripts and templates."@en ;
    schema:numberOfItems 43 ;
    schema:isPartOf <@VOICE@> ;
    schema:hasPart <@KGG@>, <@RIS@>, <@ARM@> .

dbr:Virtuoso_Universal_Server a schema:SoftwareApplication ;
    schema:name "Virtuoso Universal Server"@en ;
    schema:description "OpenLink's multi-model database server: the store for LOAM, the host of OPAL and the engine behind RDF Views over attached record systems."@en ;
    schema:provider dbr:OpenLink_Software ;
    schema:isPartOf <@VOICE@> .
""")

ORGS = [("dbr:OpenLink_Software", "OpenLink Software", "Maker of Virtuoso, VOICE and LOAM."),
        ("dbr:ServiceTitan", "ServiceTitan", "Field-service system of record that ended its Podium integration on 12 August 2026."),
        ("dbr:Podium_(company)", "Podium", "Former ServiceTitan partner that launched its own field-service platform."),
        ("dbr:Salesforce", "Salesforce", "Launched Headless 360, exposing data, workflows and permissions to agents."),
        ("dbr:ServiceNow", "ServiceNow", "Launched a migration tool to move customers off Salesforce."),
        ("dbr:Procore", "Procore", "Named among incumbents with relationships and trust."),
        ("dbr:Epic_Systems", "Epic Systems", "Electronic health record maker whose scribe product shares the medical-scribe figure."),
        ("dbr:Microsoft", "Microsoft", "Maker of Dragon Copilot, named in the medical-scribe figure."),
        ("dbr:LangChain", "LangChain", "Agent framework company; its co-founder defined context and knowledge."),
        ("dbr:RealPage", "RealPage", "Property-management system that blocked, then restored, new API integrations after EliseAI launched Apollo."),
        ("dbr:Yardi_Systems", "Yardi Systems", "Property-management system EliseAI builds on."),
        ("dbr:Menlo_Ventures", "Menlo Ventures", "Source of the medical-scribe spending figure."),
        ("dbr:Clayton_Christensen", "Clayton Christensen", "Author of the law of conservation of attractive profits the article invokes.")]
for iri, n, d in ORGS:
    P.append(emit(iri, ["schema:Thing"], [("schema:name", n), ("schema:description", d)]))
for iri, n, d in [("dbr:Economic_moat", "Economic moat", "A durable advantage that protects a business's returns; the subject of the article."),
                  ("dbr:Vertical_market_software", "Vertical market software", "Software built for one industry; the article's Vertical AI extends it."),
                  ("dbr:Software_as_a_service", "Software as a service", "Hosted subscription software, described in the article as a bundle of interfaces and databases."),
                  ("dbr:System_of_record", "System of record", "The authoritative store for a business's records; pushed down the stack in the article."),
                  ("dbr:Switching_barriers", "Switching barriers", "Costs of leaving a vendor; eroding as agents migrate records."),
                  ("dbr:Vendor_lock-in", "Vendor lock-in", "Dependence on one vendor; shrinks at scale in the updated chart."),
                  ("dbr:Network_effect", "Network effect", "Value that grows with users; one of the dynamic moats."),
                  ("dbr:Brand", "Brand", "Reputation that earns buyers' trust; strengthened in the article."),
                  ("dbr:Domain_knowledge", "Domain knowledge", "Expertise in an industry; both a static and a dynamic moat in the article."),
                  ("dbr:Regulatory_compliance", "Regulatory compliance", "Ongoing adherence to rules; the dynamic half of the regulatory moat."),
                  ("dbr:Large_language_model", "Large language model", "The model that feeds domain expertise in the updated flywheel."),
                  ("dbr:Model_Context_Protocol", "Model Context Protocol", "A protocol for giving agents tools and context; used by Salesforce and exposed by OPAL."),
                  ("dbr:Software_agent", "Software agent", "A program acting on a user's behalf; agents erode static moats in the article."),
                  ("dbr:Resource_Description_Framework", "Resource Description Framework", "The W3C data model LOAM and the RDF Views use."),
                  ("dbr:SPARQL", "SPARQL", "The W3C query language of the seven live queries."),
                  ("dbr:Schema.org", "Schema.org", "A shared vocabulary that generated demo classes align to."),
                  ("dbr:Open_Database_Connectivity", "Open Database Connectivity", "The standard through which Virtuoso attaches external record systems."),
                  ("dbr:Databricks", "Databricks", "The external data platform whose bakehouse sample tables Query 2 reads in place."),
                  ("dbr:Comma-separated_values", "Comma-separated values", "File format read as records by Query 1; also the export the article says dynamic moats cannot be reduced to."),
                  ("dbr:Knowledge_graph", "Knowledge graph", "A graph of entities and relationships; what RDF Views and LOAM produce."),
                  ("dbr:Provenance", "Provenance", "The record of where a statement came from; part of the trust surface."),
                  ("dbr:WebID", "WebID", "A hyperlink-based identity that agents and people can hold."),
                  ("dbr:Git", "Git", "Version control that keeps LOAM's history, from which its rule counts are taken."),
                  ("dbr:Motte-and-bailey_castle", "Motte-and-bailey castle", "The castle metaphor the article uses for the wedge and its modules.")]:
    P.append(emit(iri, ["schema:DefinedTerm"], [("schema:name", n), ("schema:description", d)]))

P.append(emit(":howto", ["schema:HowTo"], [("schema:name", "How to build a System of Action with VOICE and LOAM"),
                                           ("schema:description", "Eight steps drawn from VOICE and LOAM documentation and the live examples, set against Euclid's playbook: leave records in place, align vocabularies, load knowledge, wedge at the decision, record outcomes, turn corrections into rules, reuse, and keep trust open."),
                                           ("schema:isPartOf", R(":meshup")), ("schema:about", R("<@VOICE@>, <@LOAM@>")), ("schema:step", R(refs(*[":hs%d" % i for i in range(1, len(HOWTO) + 1)])))]))
for i, (n, t) in enumerate(HOWTO, 1):
    P.append(emit(":hs%d" % i, ["schema:HowToStep"], [("schema:name", n), ("schema:text", t), ("schema:position", R(str(i))), ("schema:isPartOf", R(":howto"))]))

qs = [":q%d_faq" % i for i in range(1, len(FAQ) + 1)]
P.append(emit(":faq", ["schema:FAQPage"], [("schema:name", "Systems of Action with VOICE and LOAM: Frequently Asked Questions"), ("schema:isPartOf", R(":meshup")),
                                           ("schema:mainEntity", R(refs(*qs))), ("schema:hasPart", R(refs(*qs)))]))
for n, (q, a) in enumerate(FAQ, 1):
    P.append(emit(":q%d_faq" % n, ["schema:Question"], [("schema:isPartOf", R(":faq")), ("schema:name", q), ("schema:acceptedAnswer", R(":a%d_faq" % n))]))
    P.append(emit(":a%d_faq" % n, ["schema:Answer"], [("schema:isPartOf", R(":faq")), ("schema:name", "Answer %d: %s" % (n, q)), ("schema:text", a)]))

P.append(emit(":glossary", ["schema:DefinedTermSet"], [("schema:name", "Systems of Action with VOICE and LOAM: Glossary"), ("schema:isPartOf", R(":meshup")),
                                                       ("schema:hasDefinedTerm", R(", ".join(t[0] for t in GLOSSARY))), ("schema:hasPart", R(", ".join(t[0] for t in GLOSSARY)))]))
for iri, name, desc in GLOSSARY:
    if name is None:
        P.append("\n%s a schema:DefinedTerm ;\n    schema:inDefinedTermSet :glossary ;\n    skos:inScheme :glossary .\n" % iri)
    else:
        P.append("\n%s a schema:DefinedTerm ;\n    schema:name %s ;\n    schema:description %s ;\n    schema:inDefinedTermSet :glossary ;\n    schema:isPartOf :glossary ;\n    skos:inScheme :glossary .\n" % (iri, lit(name), lit(desc)))

P.append("""
<@KGG@> a schema:SoftwareApplication ;
    schema:name "kg-generator skill"@en ;
    schema:url <https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/kg-generator> ;
    schema:description "Generates RDF knowledge graphs from documents and web pages using schema.org terms."@en .

<@RIS@> a schema:SoftwareApplication ;
    schema:name "rdf-infographic-skill"@en ;
    schema:url <https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/rdf-infographic-skill> ;
    schema:description "Turns RDF knowledge graphs into interactive HTML infographics with a KG Explorer and SPARQL workbench."@en .

:secQueries a schema:CreativeWork ;
    schema:name "Sample SPARQL queries over this companion graph"@en ;
    schema:isPartOf <@GRAPH@> .
""")
for i, (k, name, desc, text) in enumerate(QUERIES, 1):
    P.append(query_block(i, k, name, desc, text))

doc = "".join(P)
doc = (doc.replace("@PARTS@", ", ".join(":" + k for k in PARTS_KEYS)).replace("@SRC@", SRC).replace("@NOW@", NOW)
       .replace("@CITED@", ", ".join(c[0] for c in CITED)).replace("@PEOPLE@", ", ".join(":" + p[0] for p in PEOPLE))
       .replace("@KS@", KS).replace("@VOICE@", VOICE).replace("@LOAM@", LOAM).replace("@ARM@", ARM).replace("@GRAPH@", GRAPH)
       .replace("@KGG@", KGG).replace("@RIS@", RIS))
doc = re.sub(r"(?<![\w<#])dbr:([A-Za-z0-9_().'-]*[A-Za-z0-9_)])", lambda m: "<" + D + m.group(1) + ">", doc)

PROSE_PREDICATES = r"(?:schema:description|schema:abstract|schema:text|rdfs:comment|schema:conditionsOfAccess|:evidenceTier|cdx:stance)"


def expand_acronyms(turtle):
    """Step 93: first use of each acronym in this document's prose literals becomes 'Full Term (ACRONYM)'"""
    from acronyms import Expander
    ex = Expander()
    lit_re = re.compile(r'(' + PROSE_PREDICATES + r'\s+)("""[\s\S]*?"""|"(?:[^"\\\n]|\\.)*")(@en)')

    def one(m):
        q = m.group(2)
        body = q[3:-3] if q.startswith('"""') else q[1:-1]
        new = ex.text(body)
        return m.group(1) + (('"""%s"""' % new) if q.startswith('"""') else ('"%s"' % new)) + m.group(3)
    return lit_re.sub(one, turtle)


doc = expand_acronyms(doc)

if __name__ == "__main__":
    OUT.write_text(doc, encoding="utf-8")
    import rdflib  # noqa: E402
    g = rdflib.Graph(); g.parse(str(OUT), format="turtle")
    print("wrote", OUT, "triples", len(g))
