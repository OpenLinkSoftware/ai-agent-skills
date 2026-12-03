#!/usr/bin/env python3
"""RDF companion: Neo4j, 'Document Intelligence is now generally available' (blog post, 2026-12-03), read against VOICE.
Source read in full on 2026-12-03 (its visible byline differs from its JSON-LD author; the byline is used). DBpedia IRIs are used
only where a dbpedia.org/sparql check returned triples on 2026-12-03. Live results come from runs/*.json, anonymous SPARQL on
linkeddata.uriburner.com run on 2026-12-03 over two PDF graphs made by OPAL batch mode and eight URIBurner weblog graphs."""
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
STEM = "neo4j-document-intelligence-vs-voice-meshup-claude_opus_5_5-1"
OUT = ROOT / "rdf" / (STEM + ".ttl")
SRC = "https://neo4j.com/blog/news/document-intelligence-is-now-generally-available-build-a-knowledge-graph-from-your-documents-in-neo4j-aura/"
ART = SRC
GRAPH = "https://linkeddata.uriburner.com/DAV/demos/daas/" + STEM + ".ttl"
ENDPOINT = "https://linkeddata.uriburner.com/sparql"
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
D = "http://dbpedia.org/resource/"
BASE = SRC + "#"
HC = BASE + "authorMichaelHunger"
AUTHORS = [("authorFiratTekiner", "Firat Tekiner"), ("authorEstelleScifo", "Estelle Scifo"), ("authorMichaelHunger", "Michael Hunger")]
KS = "https://www.linkedin.com/in/kidehen#this"
VOICE = "https://www.openlinksw.com/voice/#this"
LOAM = "https://www.openlinksw.com/loam/#this"
GH = "https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/"
ARM = GH + "agent-rdf-memory#this"
KGG = GH + "kg-generator#this"
RIS = GH + "rdf-infographic-skill#this"
UBPDF = "https://linkeddata.uriburner.com/DAV/docs-for-knowledge-graph-and-embeddings-generation/UB-PDFs/"
PDF_NV = UBPDF + "nvidia-on-agent-controlled-context.pdf"
PDF_TR = UBPDF + "the-new-trust-architecture-for-AI-whitepaper-en.pdf"
VEC = "https://vec.demo.openlinksw.com/sparql"
DAVD = "https://linkeddata.uriburner.com/DAV/demos/daas/"
WEBLOG = "https://linkeddata.uriburner.com/weblog/?post="
POST_BLW = WEBLOG + "beyond-llm-wiki-and-query-claude_sonnet_5_5.html"
POST_SLW = WEBLOG + "llm-wiki-graph-neo4j-vs-agent-rdf-memory-claude_sonnet_5-1.html"
POST_YLD = WEBLOG + "tony-seale-yaml-ld-vault-ld-claude_sonnet_5-1.html"
RUN_DAY = ("3 December 2026", "2026-12-03")

# ── The Neo4j post, section by section ──────────────────────────────────────────
SECTIONS = [
    ("secGa", "Generally available on every AuraDB tier",
     "Document Intelligence is now generally available in Neo4j AuraDB on the Free, Professional and Business Critical tiers. It builds a knowledge graph from documents a team already has, without extraction code: it extracts entities and relationships, connects them to the existing graph and keeps links back to the source passages.",
     [("pGaAdds", "What general availability adds to the June preview",
       "The preview capped each job at 20 documents. General availability adds managed imports of thousands of documents per job, extraction from images and tables, entity resolution against data already in AuraDB, and an API to start and monitor imports from a team's own pipelines."),
      ("pFileTypes", "Files and where they come from",
       "Text files, PDF files and Microsoft Word files, uploaded from a local machine or read from a cloud source connection set up in the console: Amazon S3, Google Cloud Storage or Azure Blob Storage.")]),
    ("secModel", "Start from a question, not an ontology",
     "A user describes what the graph should answer, for example which products are affected by a supplier's contractual obligations. The Document Intelligence assistant samples the collection, proposes entities, properties and relationships, and applies requested changes. No ontology has to be designed first, an existing graph model can be built on, and one collection can serve several models.",
     [("pAssistant", "An assistant that proposes the model",
       "The assistant in the Aura console samples the documents, proposes a graph model, applies changes on request, starts the import and reports progress."),
      ("pCanvas", "A canvas for the same model",
       "The same model can be edited visually on a canvas: add relationships, change properties, or check that a business rule can be represented. The post asks reviewers whether labels fit, whether relationships answer the questions, and whether property types and descriptions guide extraction."),
      ("pContract", "A modeling example: the contract in the middle",
       "In the post's supplier example, a Contract node placed between Supplier and Product represents the obligations of each agreement.")]),
    ("secImport", "A managed import across the collection",
     "Model design is kept apart from the managed job, so extraction choices can be reviewed on a sample before they apply to the whole collection. The background job parses each document, extracts entities and relationships from text and interprets images and tables, resolves duplicates and writes the result to AuraDB, with status shown in the console.",
     [("pPreview", "Preview a sample first",
       "With local files, a sample of the extracted graph can be previewed before the full import. Entity resolution runs during the managed import, not in the preview."),
      ("pRetries", "Retries for long jobs",
       "The post says retries make longer jobs more resilient.")]),
    ("secResolution", "Entity resolution",
     "The import normalizes names, finds candidate matches, scores their similarity and merges the matches, within the job and against data already in AuraDB. The post's example treats Apple, Apple Inc. and APPLE INC. as one supplier, and adds that similar names do not always mean the same thing, so results should be reviewed.",
     []),
    ("secOutput", "What lands in the graph",
     "The import writes document nodes and chunk nodes alongside the entities and relationships of the chosen model. Chunks hold the extracted text or an image description, with an embedding for similarity search, and every entity links back to the chunks it was found in. Applications find a passage by similarity, traverse to connected entities and return the source passages, in GraphRAG and agent workflows.",
     [("pUseCases", "Where the post sees it used",
       "Procurement (suppliers, contracts and affected products), maintenance (equipment, components and procedures across manuals) and research (findings from new papers linked to an existing graph).")]),
    ("secApi", "Automation through the Aura API",
     "The managed import can be started from a team's own pipelines, such as scheduled loads, through the unstructured import jobs endpoint of the Aura API, which is in beta. The graph model is downloaded from the console as a graph schema and passed with the request; data sources are configured in the console for now.",
     []),
    ("secRoadmap", "What the post says comes next",
     "Listed as roadmap, not as available: Model Context Protocol (MCP) and command-line access, API support for data sources and graph models, structured data such as CSV and JSON through the same experience, saved job specifications that rerun as sources change, quality checks on every run, bring-your-own-model support, and deployment options that include self-managed Neo4j.",
     []),
]

# one headline figure per section of the post, from the post's own text (shown as the section's big number)
SECTION_STATS = {
    "secGa": ("20 → thousands", "Documents per job: the preview's cap, and what a managed import handles at general availability."),
    "secModel": ("Question first", "The user states what the graph should answer; no ontology has to be designed first."),
    "secImport": ("Sample, then all", "Extraction choices are previewed on a sample before the background job runs across the collection."),
    "secResolution": ("3 names, 1 supplier", "Apple, Apple Inc. and APPLE INC. resolve to one entity in the post's example; review is advised."),
    "secOutput": ("Entity → chunk → source", "Every entity links to the chunks it came from, and every chunk to its document."),
    "secApi": ("Beta", "The Aura API's unstructured import jobs endpoint starts and monitors imports from a team's own pipelines."),
    "secRoadmap": ("7 roadmap items", "From MCP and command-line access to self-managed deployment, listed as coming, not as available."),
}

# key phrases in the abstract, each linked to the part of the page that shows it (HTML short version and Markdown synopsis)
DECK_LINKS = [
    ("an assistant proposes a graph model from a sample of text, PDF or Word files", "model"),
    ("a managed import extracts entities and relationships, including from images and tables", "import"),
    ("resolves duplicates", "resolution"),
    ("writes chunks with embeddings that link back to their sources", "output"),
    ("These notes set VOICE beside each stage", "glance"),
    ("OPAL batch mode turns a folder of PDFs into one schema.org graph per document", "r-opal-batch"),
    ("the URIBurner weblog grows the same way, one source at a time, through the Beyond LLM Wiki pattern", "r-llm-wiki"),
    ("two PDF graphs (an NVIDIA technical report and a DigiCert whitepaper)", "pdf-graphs"),
    ("eight weblog graphs built from X articles, videos, LinkedIn posts and a CSV export", "weblog-demos"),
    ("Six live queries", "live"),
    ("runs vector similarity search inside SPARQL", "query-7"),
    ("Twelve dimensions record how the two relate", "comparison"),
    ("what is not built or not demonstrated here", "not-built"),
]

# ── The VOICE side (containment: memory, agent, skills, tools; data spaces outside) ──
MESH = [
    ("secVoice", "Where VOICE fits",
     "VOICE, the Virtuoso Open Interoperable Context Engine, comprises LOAM (memory), OPAL (the agent surface), the OpenLink Agent Skills and their tools. It works as a semantic layer: ontologies, starting with schema.org and extended by domain terms, laid over loosely coupled data spaces (databases, knowledge bases, filesystems and APIs) that Virtuoso reaches over open standards, so graphs made from different documents answer to the same terms. Documents enter VOICE as files in a filesystem data space, such as a WebDAV folder, and leave it as named graphs that agents query.",
     [("vLoam", "Memory: LOAM governs how documents become graphs",
       "LOAM keeps standing instructions as numbered how-to steps, detail rules as how-to files and every session as a record, all RDF in files and Virtuoso named graphs. Counted in the repository on 3 December 2026: 376 steps in preferences.ttl, 234 public how-to files and 512 session records; among them are the rules for entity IRIs, provenance and validation that every generated graph follows. It is in daily use: every collection on the URIBurner weblog is built under its rules."),
      ("vAgent", "Agent: OPAL runs the language model and exposes the results",
       "OPAL, installed into Virtuoso as a VAD package, integrates large language models, including a batch mode that processes a folder of documents, and exposes the resulting graphs through an MCP server, OpenAPI functions and an A2A Agent Card (documented by OpenLink)."),
      ("vSkills", "Skills: document-to-graph procedures as SKILL.md contracts",
       "The ai-agent-skills repository holds 43 committed skills on 3 December 2026; kg-generator turns a document or URL into RDF and rdf-infographic-skill turns that RDF into a reader-facing page, each with validators."),
      ("vData", "Data spaces under a semantic layer: documents stay where they are published",
       "Databases, knowledge bases, filesystems and APIs sit outside memory, loosely coupled. Over them VOICE lays a semantic layer of ontologies, so every document graph uses the same schema.org types for its articles, questions, defined terms, how-to steps and figures (Queries 2 to 5) and shares identifiers with other documents (Query 6). A PDF in a WebDAV folder keeps its URL, and that URL becomes the IRI of the named graph made from it.")]),
    ("secRoutes", "Two routes from documents to a graph in VOICE",
     "VOICE turns documents into graphs in two ways shown here: OPAL batch mode over a folder of PDFs, and the Beyond LLM Wiki pattern, in which a skill processes one source at a time. Both write RDF named with schema.org and domain terms, one named graph per document.",
     [("rOpalBatch", "OPAL batch mode: a folder of PDFs becomes graphs",
       "PDFs placed in the URIBurner WebDAV folder docs-for-knowledge-graph-and-embeddings-generation/UB-PDFs are processed in OPAL's batch mode by a large language model into schema.org RDF. Each PDF gets its own named graph, whose IRI is the PDF's URL, holding the article, its sections and authors, a FAQ, a glossary, how-to guides and every figure. The NVIDIA technical report on model-driven context management yielded 608 triples, and DigiCert's The New Trust Architecture for AI whitepaper yielded 739 (counted 3 December 2026)."),
      ("rLlmWiki", "Beyond LLM Wiki: one source at a time, by a skill",
       "The URIBurner weblog is itself built with the LLM Wiki pattern: an Agent Skill turns each source (an X article, an X video, a LinkedIn post, a CSV export, a set of web articles) into RDF, uploads it over WebDAV, and the document URL becomes the graph IRI. A scheduler such as cron, Claude Coworker or Codex Automations repeats this for the next source, so the graph grows one document at a time. Every run loads LOAM first, so each post is built under the rules learned so far, and reviews of the posts feed new rules back: the Knowledge Factory meshup in the library below, reviewed on 21 November 2026, produced the rule that keeps build plans out of reader-facing prose."),
      ("rIdentity", "Hyperlinks name what the documents share",
       "Entities are named with IRIs, and where two documents mention the same thing they can use the same IRI, such as a DBpedia resource. Query 6 finds 8 DBpedia IRIs that occur in two or three of the ten graphs, connecting those documents without a merge step. Virtuoso can also reconcile identities by reasoning over owl:sameAs and inverse-functional properties at query time (documented by OpenLink; not run here)."),
      ("rOpen", "Open formats from file to query",
       "Each graph is RDF, written in RDF-Turtle by default and convertible to JSON-LD or other RDF serializations without loss of meaning, and is queried with SPARQL or with SQL through SPASQL. Access to the WebDAV folders and graphs is governed by attribute-based access control (ABAC).")]),
    ("secDemos", "Ten documents, ten graphs: two PDFs and eight URIBurner weblog demos",
     "Two PDFs turned into graphs by OPAL batch mode, and eight weblog collections built from eight kinds of source; each graph is loaded on URIBurner under its own IRI.",
     []),
    ("secLive", "Live: ten documents, ten named graphs, and vector search",
     "Each card shows a query, the rows it returned on 3 December 2026 and a link that runs it again without signing in: Queries 1 to 6 on URIBurner, Query 7 on vec.demo.openlinksw.com.",
     [("lLibrary", "Ten graphs, one query",
       "Query 1 counts entities, questions, defined terms and how-to steps in two PDF graphs and eight weblog graphs at once: from 85 to 235 typed entities each."),
      ("lPdfContent", "What a PDF becomes",
       "Queries 2 to 4 read the two PDF graphs: 22 question-and-answer pairs from the NVIDIA report, and 18 defined terms and 15 how-to steps from the DigiCert whitepaper."),
      ("lFigures", "Figures are described, not skipped",
       "Query 5 returns 35 figures from the two PDFs, each with a title and a description of what it shows, such as compaction rates by model."),
      ("lVector", "Vector similarity inside SPARQL",
       "Query 7 runs bif:vector_search on vec.demo.openlinksw.com: 'build a knowledge graph from documents' returns ten hits ranked by score, led by the DBpedia entry Knowledge graph (0.891) and OpenLink's FAQ What is a Virtuoso Knowledge Graph? (0.885), each with its type and graph."),
      ("lShared", "Shared identifiers across documents",
       "Query 6 returns 8 DBpedia IRIs that occur in more than one graph, among them OpenLink Software, RDF and Virtuoso in three each.")]),
    ("secDimensions", "Twelve dimensions side by side",
     "Each dimension sets what the Neo4j post describes beside what VOICE documents or demonstrates, with the relation between them and the evidence behind it.",
     []),
    ("secNotBuilt", "What is not built or not demonstrated here",
     "The Neo4j post does not mention VOICE, so the mapping is this collection's. These points are outside what the collection built or ran.",
     [("nbThroughput", "No throughput was measured",
       "Two PDFs and eight weblog sources are shown. No VOICE run over thousands of documents, like the managed import the post describes, was timed or demonstrated here."),
      ("nbWord", "Word files and cloud buckets were not tried",
       "The examples are PDFs, web pages, X posts, LinkedIn posts and a CSV export. No Microsoft Word file and no Amazon S3, Google Cloud Storage or Azure Blob source was processed here."),
      ("nbVectors", "Similarity search did not run over these ten graphs",
       "Query 7 shows vector similarity search on vec.demo.openlinksw.com over the indexes held there (DBpedia, the Virtuoso documentation and OpenLink FAQs). The ten document graphs are on URIBurner, where no vector index is used, so no similarity query over them is shown."),
      ("nbResolution", "No name-similarity merge was run",
       "Query 6 shows documents sharing IRIs. A resolution step that scores and merges differently spelled names, as the post describes, was not run on these graphs."),
      ("nbAssistant", "No conversational model designer",
       "VOICE extracts against schema.org and domain terms. A console assistant and canvas that propose and edit a graph model from a sample, as Neo4j describes, is not part of what this collection shows.")]),
]

PIPELINE_MAP = [  # the post's pipeline stages, each with its VOICE counterpart
    ("mapSources", "Add documents", "Files in a WebDAV folder (filesystem data space) or any source URL given to a skill."),
    ("mapModel", "Design the graph model", "schema.org plus domain ontologies as the default target, refined by LOAM rules and skill contracts."),
    ("mapExtract", "Parse and extract, including images and tables", "OPAL batch mode or kg-generator: a language model writes RDF, with figures described as ImageObject entities."),
    ("mapResolve", "Resolve entities", "Shared IRIs (for example DBpedia) and, at query time, owl:sameAs and inverse-functional reasoning."),
    ("mapImport", "Import and write", "One named graph per document, its IRI the document URL, loaded into Virtuoso."),
    ("mapUse", "Search, traverse, GraphRAG, agents", "SPARQL, SQL and SPASQL, natural language through OPAL, and MCP, OpenAPI and A2A access."),
]

DEMOS = [  # key, post stem, title, kind of source, source url or None, graph path, date
    ("demoBeyondWiki", "beyond-llm-wiki-and-query-claude_sonnet_5_5", "Beyond LLM Wiki: build and query Knowledge Graphs progressively",
     "Web article: the pattern itself", None, "beyond-llm-wiki-and-query-claude_sonnet_5_5.ttl"),
    ("demoScalingWiki", "llm-wiki-graph-neo4j-vs-agent-rdf-memory-claude_sonnet_5-1", "Scaling the LLM Wiki: Neo4j's Property Graph vs. agent-rdf-memory's Living RDF Layer",
     "Three articles meshed: a Neo4j post and two OpenLink articles", None, "llm-wiki-graph-neo4j-vs-agent-rdf-memory-claude_sonnet_5-1.ttl"),
    ("demoKnowledgeFactory", "langchain-knowledge-factory-vs-voice-meshup-claude_opus_5_5-1", "Knowledge Factory, Read Against VOICE",
     "X article", "https://x.com/hwchase17/status/2124181216719151585", "langchain-knowledge-factory-vs-voice-meshup-claude_opus_5_5-1.ttl"),
    ("demoYamlLd", "tony-seale-yaml-ld-vault-ld-claude_sonnet_5-1", "YAML-LD, Vault-LD & the LLM Wiki",
     "LinkedIn post", None, "tony-seale-yaml-ld-vault-ld-claude_sonnet_5-1.ttl"),
    ("demoVocabulary", "tony-seale-vocabulary-erosion-mesh-claude_sonnet_5-1", "Seale's Law: Vocabulary Erosion, Meshed With a Four-Document Corroboration Set",
     "Four documents corroborating one post", None, "tony-seale-vocabulary-erosion-mesh-claude_sonnet_5-1.ttl"),
    ("demoGrokVideo", "grok-genjutsu-object-swap-conversation-gpt-6-1", "How an X Video Tutorial Became an RDF Conversation",
     "X video tutorial and a Grok conversation", "https://x.com/0xScottlai/status/2102573161283985472", "grok-genjutsu-object-swap-conversation-gpt-6-1.ttl"),
    ("demoScobleVideo", "scobleizer-semantic-web-ai-agents-openlink-video-gpt5-chat-1", "Robert Scoble on Semantic Web, AI agents, and OpenLink video",
     "Video post on X", "https://x.com/Scobleizer/status/2052781285417082925", "scobleizer-semantic-web-ai-agents-openlink-video-gpt5-chat-1.ttl"),
    ("demoLinkedInCsv", "linkedin-anonymized-showcase-gpt_6-1", "A Knowledge Graph from LinkedIn CSV Exports",
     "CSV export (anonymized LinkedIn connections)", None, "linkedin-anonymized-showcase-gpt_6-1/Connections.ttl"),
]

# key, name, description, relation, evidence tier, (Neo4j stance, text), (VOICE stance, text), live-query refs
DIMS = [
    ("dimStart", "Where modeling starts", "How the shape of the graph is decided before extraction.", "different starting point",
     "Stated in the Neo4j post; demonstrated on URIBurner (Queries 2 to 5 return schema.org types).",
     ("A business question, then a proposed model", "The user states what the graph should answer; the assistant samples the collection and proposes entities, properties and relationships, with no upfront ontology."),
     ("Shared vocabularies as the default target", "Extraction writes schema.org terms (Article, Question, DefinedTerm, HowTo, ImageObject) plus domain terms; LOAM rules and skill contracts set what each graph must contain."), ["q2", "q3", "q4", "q5"]),
    ("dimSources", "Kinds of source", "Which documents and locations a run can read.", "both address",
     "Stated in the Neo4j post; demonstrated on URIBurner (Query 1 covers ten graphs from six kinds of source).",
     ("Text, PDF and Word, local or in cloud buckets", "Local upload, or Amazon S3, Google Cloud Storage and Azure Blob Storage connections set up in the console."),
     ("PDFs in a WebDAV folder, and any source URL", "OPAL batch mode reads PDFs from a WebDAV folder; skills read X articles, X videos, LinkedIn posts, CSV exports and web articles."), ["q1"]),
    ("dimScale", "Running over a whole collection", "How a run covers many documents.", "both address",
     "Stated in the Neo4j post; stated by OpenLink for OPAL batch mode; two PDFs demonstrated, no throughput measured here.",
     ("A managed background job", "Thousands of documents per job, with retries and status in the console."),
     ("Batch mode over a folder, or a scheduled skill", "OPAL batch mode processes the PDFs in a folder; in the Beyond LLM Wiki pattern a scheduler runs a skill once per source."), ["q1"]),
    ("dimFigures", "Images and tables", "Whether content outside running text is captured.", "both address",
     "Stated in the Neo4j post; figures demonstrated on URIBurner (Query 5); tables not checked separately.",
     ("Images and tables interpreted", "New with general availability; a chunk holds the extracted text or an image description."),
     ("Each figure is an ImageObject", "The PDF graphs carry 35 figures, each with a title and a description of what it shows."), ["q5"]),
    ("dimIdentity", "Recognizing the same entity", "How two mentions of one thing become one node or one identifier.", "different mechanism",
     "Stated in the Neo4j post; shared IRIs demonstrated on URIBurner (Query 6); query-time reasoning documented by OpenLink and not run here.",
     ("Score names and merge", "Normalize names, find candidates, score similarity and merge, within the job and against existing AuraDB data; review advised."),
     ("Name with IRIs; reason at query time", "Documents that mention the same thing can share one IRI; owl:sameAs and inverse-functional properties let Virtuoso treat different IRIs as one when a query asks it to."), ["q6"]),
    ("dimOutput", "What the graph holds", "The kinds of node or entity a document produces.", "different representation",
     "Stated in the Neo4j post; demonstrated on URIBurner (Queries 1 to 5).",
     ("Documents, chunks with embeddings, model entities", "Chunk nodes hold text or image descriptions with embeddings; entities from the model link to the chunks they came from."),
     ("An article and its parts in schema.org terms", "Each document becomes an article with sections, authors, citations, a FAQ, a glossary, how-to guides and figures; no chunk layer is written."), ["q1", "q2", "q3", "q4", "q5"]),
    ("dimProvenance", "Tracing a statement to its source", "How a reader gets from an entity back to the document.", "both address",
     "Stated in the Neo4j post; demonstrated on URIBurner (every result IRI in Queries 2 to 5 starts with the PDF's URL).",
     ("Entity to chunk to document", "Every entity links to the chunks it was found in, and chunks belong to document nodes."),
     ("The source is in the identifier", "The graph IRI is the document URL, and every entity IRI is a fragment of it, so each identifier names its source."), ["q2", "q3", "q4", "q5"]),
    ("dimRetrieval", "How applications use the graph", "The retrieval methods available to applications and agents.", "both address",
     "Stated in the Neo4j post; SPARQL demonstrated on URIBurner (Queries 1 to 6); vector similarity search demonstrated on vec.demo.openlinksw.com (Query 7); SQL, SPASQL and natural-language access documented by OpenLink.",
     ("Similarity search, traversal, GraphRAG", "Find a passage by embedding similarity, traverse to connected entities, return source passages."),
     ("SPARQL, SQL, vector similarity and natural language", "SPARQL and SPASQL over the named graphs, vector similarity search inside SPARQL through bif:vector_search (Query 7), and natural-language requests through OPAL."), ["q1", "q2", "q3", "q4", "q5", "q6", "q7"]),
    ("dimAutomation", "Automation and agent access", "How pipelines and agents start runs and reach results.", "both address",
     "Stated in the Neo4j post; documented by OpenLink.",
     ("Aura API now; MCP and a CLI on the roadmap", "The unstructured import jobs endpoint (beta) starts and monitors imports; MCP and command-line access are listed as coming."),
     ("MCP, OpenAPI and A2A through OPAL", "OPAL exposes an MCP server, OpenAPI functions and an A2A Agent Card; skills run under any agent harness and any scheduler."), []),
    ("dimModel", "Data model and query language", "How the graph is represented and queried.", "different representation",
     "Stated in the Neo4j post (AuraDB); stated by OpenLink; the W3C standards named are published Recommendations.",
     ("A property graph in AuraDB", "The post names AuraDB as the store and names no query language."),
     ("RDF, with SPARQL and SQL", "Each graph is RDF in Virtuoso, written in RDF-Turtle by default (any other RDF format, such as JSON-LD, is also supported), named with schema.org, and queried with SPARQL or SQL."), ["q1"]),
    ("dimReview", "Review before scale", "Where people check the extraction before it spreads.", "both address",
     "Stated in the Neo4j post; documented in the kg-generator skill and LOAM.",
     ("Design on a sample, preview, then import", "Model and extraction choices are reviewed on a sample, and resolution results should be reviewed."),
     ("Review step, validators and recorded corrections", "kg-generator presents extra questions, terms and entity types for approval and runs a compliance validator; LOAM turns each correction into a dated rule."), []),
    ("dimDeploy", "Where it runs", "The deployment options described.", "both address",
     "Stated in the Neo4j post; stated by OpenLink; the hosted URIBurner instance demonstrated here.",
     ("AuraDB Free, Professional and Business Critical", "Generally available on these managed tiers; self-managed Neo4j is listed as roadmap."),
     ("Virtuoso, hosted or self-managed", "The examples run on the hosted URIBurner instance; Virtuoso also installs on a team's own servers or cloud accounts."), []),
]

FAQ = [
    ("What did Neo4j make generally available?", "Document Intelligence in AuraDB: a console feature that builds a knowledge graph from text, PDF and Word files without extraction code."),
    ("What does general availability add over the preview?", "Thousands of documents per job instead of 20, images and tables, entity resolution against existing AuraDB data, and an API for imports."),
    ("What is VOICE?", "OpenLink's Virtuoso Open Interoperable Context Engine: memory, an agent surface and skills over a semantic layer of ontologies laid on loosely coupled databases, knowledge bases, filesystems and APIs."),
    ("Where is LOAM used today?", "Building the URIBurner weblog with the Beyond LLM Wiki pattern: each run loads LOAM's rules before turning a source into a post, and reviews of posts become new rules."),
    ("How does VOICE turn a PDF into a knowledge graph?", "OPAL batch mode processes the PDFs in a WebDAV folder with a large language model and writes one schema.org graph per PDF, named by the PDF's URL."),
    ("What is the Beyond LLM Wiki pattern?", "A skill turns one source at a time into RDF and uploads it, and a scheduler repeats the step, so the graph grows with each document."),
    ("Is the URIBurner weblog built that way?", "Yes; each collection sampled here was generated from its sources by skills and loaded as its own named graph (Query 1)."),
    ("How do the two approaches handle the same entity in two documents?", "Neo4j scores and merges similar names; VOICE names entities with IRIs that documents can share (Query 6) and can reason over owl:sameAs at query time."),
    ("Are figures captured?", "Both describe them: Neo4j interprets images and tables, and the VOICE PDF graphs hold 35 described figures (Query 5)."),
    ("Can I run the queries myself?", "Yes; Queries 1 to 6 run on the public URIBurner endpoint and Query 7 on vec.demo.openlinksw.com, all without signing in."),
    ("Does Virtuoso support vector similarity search?", "Yes; bif:vector_search runs inside a SPARQL query, and Query 7 ranks ten hits for 'build a knowledge graph from documents' on vec.demo.openlinksw.com."),
    ("What does this collection not show?", "Throughput over thousands of documents, Word files, cloud buckets, similarity search over these ten graphs, name-similarity merging and a conversational model designer."),
    ("Where do agents reach the results?", "Neo4j lists the Aura API now with MCP and a CLI on its roadmap; VOICE exposes MCP, OpenAPI and A2A through OPAL."),
]

GLOSSARY = [
    (":termDocumentIntelligence", "Document Intelligence", "Neo4j's AuraDB feature that builds a knowledge graph from documents through an assistant, a canvas and a managed import."),
    (":termGraphModel", "Graph model", "The labels, properties and relationships that extraction fills in; in the post the assistant proposes it from a sample."),
    (":termManagedImport", "Managed import", "Neo4j's background job that parses, extracts, resolves and writes a document collection to AuraDB."),
    (":termChunk", "Chunk", "In the post's output, a node holding a passage of text or an image description with an embedding."),
    (":termEntityResolution", "Entity resolution", "Recognizing that two mentions refer to one thing; in the post, by normalizing, scoring and merging names."),
    (":termOpalBatchMode", "OPAL batch mode", "OPAL's large-language-model integration run over a folder of documents, writing one RDF graph per document."),
    (":termBeyondLlmWiki", "Beyond LLM Wiki pattern", "Growing a knowledge graph one source document at a time with a scheduled Agent Skill."),
    (":termNamedGraph", "Named graph", "A set of RDF statements identified by an IRI; here the IRI of a graph is the URL of the document it came from."),
    (":termHyperlinkId", "Hyperlink identifier", "An IRI that names an entity and dereferences to its description, so every document can refer to the same thing."),
    (":termSpasql", "SPASQL", "SQL with a SPARQL query embedded as a derived table, so graph results can be joined, filtered and grouped in SQL."),
    (":termVectorSearch", "Vector similarity search", "Ranking entities by how close their embeddings are to the embedding of a text; in Virtuoso, bif:vector_search does it inside a SPARQL query."),
    (":termSemanticLayer", "Semantic layer", "Ontologies, starting with shared vocabularies such as schema.org, laid over loosely coupled data spaces so graphs from different documents and systems answer to the same terms."),
    (":termAbac", "Attribute-based access control", "Access rules evaluated on attributes of the user, the resource and the request; Virtuoso uses them for WebDAV folders and graphs."),
    ("<" + LOAM + ">", None, None),
    ("<" + VOICE + ">", None, None),
]

HOWTO = [
    ("Put the documents in a WebDAV folder", "Upload the PDFs to a Virtuoso WebDAV folder; each keeps a URL, which later names its graph, and ABAC rules decide who can read it."),
    ("Run OPAL batch mode over the folder", "Let OPAL's language-model integration process each PDF into RDF named with schema.org and domain terms."),
    ("Or grow the graph one source at a time", "For web pages, posts, videos or CSV exports, run the kg-generator skill per source and schedule it, as in the Beyond LLM Wiki pattern."),
    ("Load one named graph per document", "Write each result to a named graph whose IRI is the document URL, so every entity carries its source in its identifier."),
    ("Reuse shared identifiers", "Name well-known things with existing IRIs such as DBpedia resources, so documents connect without a merge step."),
    ("Validate before publishing", "Run the compliance validator and review extra questions, terms and entity types before the graph is published."),
    ("Query across the documents", "Use SPARQL or SPASQL over several named graphs at once, as Query 1 does across ten."),
    ("Expose the graphs to agents", "Reach them through OPAL's MCP server, OpenAPI functions or A2A Agent Card, or through natural language."),
]

LIVE = [  # key, language, title, description, run file, sql name (None), app example (None)
    ("q1", "SPARQL", "Ten documents, ten named graphs",
     "Counts typed entities, questions, defined terms and how-to steps in the two PDF graphs and the eight weblog graphs, each named by the URL of its source document.",
     "q1-library.json", None, None),
    ("q2", "SPARQL", "The NVIDIA report as questions and answers",
     "Lists the question-and-answer pairs that OPAL batch mode wrote from the NVIDIA technical report PDF; each question IRI is a fragment of the PDF's URL.",
     "q2-nvidia-faq.json", None, None),
    ("q3", "SPARQL", "The DigiCert whitepaper's defined terms",
     "Lists the glossary terms written from DigiCert's The New Trust Architecture for AI PDF, with their definitions.",
     "q3-trust-terms.json", None, None),
    ("q4", "SPARQL", "The DigiCert whitepaper's how-to guides, step by step",
     "Lists each how-to guide in the whitepaper's graph with its numbered steps.",
     "q4-trust-howto.json", None, None),
    ("q5", "SPARQL", "Figures in both PDFs, described",
     "Lists every figure the two PDF graphs hold, with its title and a description of what it shows.",
     "q5-images.json", None, None),
    ("q6", "SPARQL", "Identifiers shared across documents",
     "Finds DBpedia IRIs that occur in more than one of the ten graphs, with the number of graphs each occurs in.",
     "q6-shared-iris.json", None, None),
    ("q7", "SPARQL", "Vector similarity search inside SPARQL",
     "Ranks entities on vec.demo.openlinksw.com by vector similarity to 'build a knowledge graph from documents' with bif:vector_search over all of its indexes, returning each hit's score, label, type and graph.",
     "q7-vector-search.json", None, None),
]
RUN_DATES = {}


def run_date(key):
    return RUN_DAY


RDF_VIEW_ENTITY_KEYS = set()
LANG_IRI = {"SPARQL": "dbr:SPARQL", "SPASQL": ":termSpasql"}


def run_info(key, lang, runfile, sqlname, appex):
    """returns (query text, rows, ms, run url, app url)"""
    d = json.load(open(RUNS / runfile))
    q = beautify(d["query"])  # shown, copied and run text are the same (Step 387, code-sample-coloring step 5)
    ep = d.get("endpoint") or (VEC if key == "q7" else ENDPOINT)
    run = "%s?default-graph-uri=&query=%s&format=%s&timeout=0" % (ep, up.quote(q, safe=""), up.quote("text/x-html+tr", safe=""))
    return q, d["result"]["rows"], d["result"].get("ms"), run, None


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
    ("qDimensions", "Query A: the twelve dimensions, side by side",
     "Lists each comparison dimension with the relation between the two sides and each side's stance.",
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
    ("qDemos", "Query B: the weblog demos and their sources",
     "Lists each sampled weblog collection with the kind of source it was built from and the graph that holds it.",
     """PREFIX schema: <http://schema.org/>
SELECT ?demoIri ?demo ?sourceKind ?graphIri
FROM <%s>
WHERE {
  ?demoIri a schema:BlogPosting ; schema:name ?demo ; schema:genre ?sourceKind ; schema:encoding ?graphIri ; schema:position ?pos .
}
ORDER BY ?pos""" % GRAPH),
    ("qMap", "Query C: the post's pipeline and its VOICE counterparts",
     "Lists each stage of the Document Intelligence pipeline with the VOICE counterpart this collection records.",
     """PREFIX schema: <http://schema.org/>
SELECT ?stageIri ?stage ?counterpart
FROM <%s>
WHERE {
  ?list schema:name "The post's pipeline and its VOICE counterparts"@en ; schema:itemListElement ?stageIri .
  ?stageIri schema:name ?stage ; schema:description ?counterpart ; schema:position ?pos .
}
ORDER BY ?pos""" % GRAPH),
    ("qFaq", "Query D: questions and answers",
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
    schema:name "Neo4j Document Intelligence, Read Against VOICE: RDF Companion"@en ;
    schema:description "RDF-Turtle companion for notes on Neo4j's post 'Document Intelligence is now generally available' (3 December 2026), set beside VOICE. The post's statements are modeled as its sections and claims; VOICE statements carry an evidence tier, and seven live queries (six on URIBurner over two PDF graphs made by OPAL batch mode and eight weblog graphs, one vector similarity search on vec.demo.openlinksw.com) carry the rows they returned."@en ;
    schema:inLanguage "en"@en ;
    schema:author <@KS@> ;
    schema:dateCreated "@NOW@"^^xsd:dateTime ;
    schema:dateModified "@NOW@"^^xsd:dateTime ;
    schema:isBasedOn <@SRC@> ;
    prov:wasGeneratedBy <@KGG@> .

:meshup a schema:Article ;
    schema:name "Neo4j Document Intelligence, Read Against VOICE"@en ;
    schema:headline "Neo4j Document Intelligence, Read Against VOICE"@en ;
    schema:author <@KS@> ;
    schema:datePublished "2026-12-03"^^xsd:date ;
    schema:inLanguage "en"@en ;
    schema:genre "Comparative meshup"@en ;
    schema:isBasedOn :sourceArticle ;
    schema:citation :sourceArticle, <@PDF_NV@#article>, <@PDF_TR@#article>, <@POST_BLW@> ;
    schema:description "Notes on Neo4j's Document Intelligence general availability, with VOICE set beside each stage: sources, modeling, extraction, entity resolution, output and access. Two PDFs turned into graphs by OPAL batch mode and eight URIBurner weblog collections are queried live."@en ;
    schema:abstract \"\"\"<p>Neo4j has made Document Intelligence generally available in AuraDB: an assistant proposes a graph model from a sample of text, PDF or Word files, and a managed import extracts entities and relationships, including from images and tables, resolves duplicates and writes chunks with embeddings that link back to their sources. These notes set VOICE beside each stage: a semantic layer, informed by ontologies such as schema.org, over loosely coupled data spaces (databases, knowledge bases, filesystems and APIs), with LOAM as its memory. In VOICE, OPAL batch mode turns a folder of PDFs into one schema.org graph per document, named by the PDF's URL, and the URIBurner weblog grows the same way, one source at a time, through the Beyond LLM Wiki pattern, each run loading LOAM's rules first. Six live queries read two PDF graphs (an NVIDIA technical report and a DigiCert whitepaper) and eight weblog graphs built from X articles, videos, LinkedIn posts and a CSV export, and a seventh runs vector similarity search inside SPARQL on vec.demo.openlinksw.com. Twelve dimensions record how the two relate and what each position rests on, and a closing section lists what is not built or not demonstrated here.</p>\"\"\"@en ;
    schema:about :sourceArticle, <@VOICE@>, :termDocumentIntelligence ;
    schema:mentions dbr:Neo4j, dbr:Knowledge_graph, dbr:Graph_database, dbr:PDF, dbr:Microsoft_Word, dbr:Amazon_S3, dbr:Google_Cloud_Storage, dbr:Microsoft_Azure, dbr:Record_linkage, dbr:Word_embedding, dbr:Retrieval-augmented_generation, dbr:Model_Context_Protocol, dbr:Large_language_model, dbr:Virtuoso_Universal_Server, dbr:Resource_Description_Framework, dbr:SPARQL, dbr:Schema.org, dbr:WebDAV, dbr:Nvidia, dbr:DigiCert ;
    schema:hasPart @PARTS@ ;
    prov:wasGeneratedBy <@KGG@>, <@RIS@> .

:meshupOntology a owl:Ontology ;
    schema:name "Meshup comparison vocabulary (reused)"@en ;
    schema:description "The comparison vocabulary of this collection. Position, ofDimension, ofSubject, stance, hasRelation and ComparisonDimension are the canonical corpus terms of the TBox alignment registry, bound with the cdx: prefix and not re-minted; the one term minted here records the evidence behind a dimension."@en ;
    schema:isPartOf :meshup ;
    owl:imports <https://linkeddata.uriburner.com/DAV/demos/daas/ontology-terms> .

:evidenceTier a owl:DatatypeProperty, owl:FunctionalProperty ;
    rdfs:label "evidence tier"@en ;
    rdfs:comment "Which kind of evidence a dimension rests on: stated in the Neo4j post, demonstrated on URIBurner, measured in the LOAM repository, documented by OpenLink, or not built. schema:citation points at a source and does not grade it, so a datatype property is minted for the grade."@en ;
    rdfs:domain cdx:ComparisonDimension ;
    rdfs:range xsd:string ;
    rdfs:isDefinedBy :meshupOntology ;
    rdfs:seeAlso schema:citation .

:sourceArticle a schema:BlogPosting ;
    schema:headline "Document Intelligence is now generally available: build a knowledge graph from your documents in Neo4j Aura"@en ;
    schema:name "Document Intelligence is now generally available: build a knowledge graph from your documents in Neo4j Aura"@en ;
    schema:url <@SRC@> ;
    schema:datePublished "2026-12-03"^^xsd:date ;
    schema:inLanguage "en"@en ;
    schema:author @AUTHORS@ ;
    schema:publisher dbr:Neo4j ;
    schema:description "Neo4j announces general availability of Document Intelligence in AuraDB on the Free, Professional and Business Critical tiers: an assistant and canvas for the graph model, a managed import of thousands of documents per job with image and table extraction and entity resolution, and an Aura API for imports. The page's embedded metadata names a different author from the visible byline; the visible byline is used here."@en ;
    schema:citation :previewPost, :earlierPost, :diDocs, :auraApi, :productDemo, :graphragPython, :graphAcademy, :auraConsole ;
    schema:about :termDocumentIntelligence, dbr:Knowledge_graph, dbr:Neo4j .

<@KS@> a schema:Person ;
    schema:name "Kingsley Uyi Idehen"@en ;
    schema:jobTitle "Founder and CEO of OpenLink Software"@en ;
    schema:description "Author of these notes."@en ;
    schema:worksFor dbr:OpenLink_Software .
""")
for k, n in AUTHORS:
    P.append(emit(":" + k, ["schema:Person"], [("schema:name", n), ("schema:description", "Named in the visible byline of the Neo4j post."),
                                               ("schema:worksFor", R("dbr:Neo4j"))]))

CITED = [
    (":previewPost", "Introducing Document Intelligence: from documents to a knowledge graph, right inside Aura", "https://neo4j.com/blog/genai/introducing-document-intelligence-from-documents-to-a-knowledge-graph-right-inside-aura/", "Neo4j's June preview announcement, linked from the post."),
    (":earlierPost", "Easily build a KG from your existing documents with Document Intelligence", "https://neo4j.com/blog/graph-database/easily-build-a-kg-from-your-existing-documents-with-document-intelligence/", "The earlier announcement listed in the post's resources."),
    (":diDocs", "Document Intelligence documentation", "https://neo4j.com/docs/aura/document-intelligence/introduction/", "Neo4j documentation for Document Intelligence."),
    (":auraApi", "Aura API: unstructured import jobs", "https://neo4j.com/docs/aura/platform/api/specification/?urls.primaryName=Aura%20v2beta1#/unstructured-import-jobs", "The beta API endpoint that starts and monitors managed imports."),
    (":productDemo", "Document Intelligence product demo", "https://www.youtube.com/watch?v=LDcyoq685u0", "The product demo video linked from the post."),
    (":graphragPython", "neo4j-graphrag-python", "https://github.com/neo4j/neo4j-graphrag-python", "The open-source core the post links to."),
    (":graphAcademy", "GraphAcademy course: Aura Document Intelligence", "https://graphacademy.neo4j.com/courses/aura-document-intelligence", "Neo4j's training course for the feature."),
    (":auraConsole", "Neo4j Aura console", "https://console.neo4j.io/", "Where Document Intelligence runs; the post invites readers to try it on AuraDB Free."),
]
for iri, n, u, d in CITED:
    P.append(emit(iri, ["schema:CreativeWork"], [("schema:name", n), ("schema:url", R("<%s>" % u)), ("schema:description", d), ("schema:publisher", R("dbr:Neo4j"))]))

# the two PDF graphs made by OPAL batch mode (their own IRIs, as published on URIBurner)
for pdf, head, pub, date, desc, triples in [
        (PDF_NV, "Letting Models Manage Their Own Context: Where We Stand", "dbr:Nvidia", "2026-11-25",
         "NVIDIA technical report comparing harness-driven context compaction with model-driven context management through a context API, and evaluating suffix KV cache reuse after context edits. Turned into a knowledge graph by OPAL batch mode.", 608),
        (PDF_TR, "The New Trust Architecture for AI", "dbr:DigiCert", None,
         "DigiCert whitepaper proposing 'intelligent trust' for AI agents, models and content: verifiable identity, authorization, integrity and provenance in a three-layer architecture. Turned into a knowledge graph by OPAL batch mode.", 739)]:
    props = [("schema:headline", head), ("schema:name", head), ("schema:description", desc), ("schema:publisher", R(pub)),
             ("schema:encoding", R("<%s>" % pdf)), ("schema:isPartOf", R(":rOpalBatch"))]
    if date:
        props.append(("schema:datePublished", R('"%s"^^xsd:date' % date)))
    P.append(emit("<%s#article>" % pdf, ["schema:Report"], props))
    P.append(emit("<%s>" % pdf, ["schema:MediaObject", "schema:Dataset"], [
        ("schema:name", head + " (PDF and its named graph)"), ("schema:encodingFormat", "application/pdf"),
        ("schema:description", "The PDF file on URIBurner; the same URL is the IRI of the named graph OPAL batch mode wrote from it, %d triples on 3 December 2026." % triples),
        ("schema:size", R(str(triples))), ("schema:contentUrl", R("<%s>" % pdf)), ("prov:wasGeneratedBy", R(":termOpalBatchMode"))]))

for iri, n, d, dp in [(POST_BLW, "Beyond LLM Wiki: build and query Knowledge Graphs progressively",
                       "URIBurner weblog post: an Agent Skill turns any document URL into RDF and uploads it over WebDAV, where the document URL becomes the graph IRI; a scheduler repeats this for the next document, and queries apply reasoning over the growing graph.", "2026-11-10"),
                      (POST_SLW, "Scaling the LLM Wiki: Neo4j's Property Graph vs. agent-rdf-memory's Living RDF Layer",
                       "URIBurner weblog post comparing a property-graph overlay for an LLM wiki with an LLM-driven RDF overlay and agent-rdf-memory as agent long-term memory.", "2026-09-02")]:
    P.append(emit("<" + iri + ">", ["schema:BlogPosting"], [("schema:name", n), ("schema:headline", n), ("schema:description", d),
             ("schema:url", R("<%s>" % iri)), ("schema:datePublished", R('"%s"^^xsd:date' % dp)), ("schema:author", R("<@KS@>")),
             ("schema:isPartOf", R("<https://linkeddata.uriburner.com/weblog/>")), ("schema:about", R("<@VOICE@>"))]))
P.append(emit("<https://linkeddata.uriburner.com/weblog/>", ["schema:Blog"], [("schema:name", "URIBurner weblog"), ("schema:url", R("<https://linkeddata.uriburner.com/weblog/>")),
                                                                              ("schema:description", "Weblog of RDF and HTML collections published on URIBurner, each generated from its sources by skills and loaded as a named graph.")]))

PARTS_KEYS = [s[0] for s in SECTIONS] + [m[0] for m in MESH] + ["howto", "faq", "glossary"]
for pos, (key, title, abstract, parts) in enumerate(SECTIONS, 1):
    P.append(emit(":" + key, ["schema:CreativeWork"], [
        ("schema:name", title), ("schema:position", R(str(pos))), ("schema:abstract", abstract),
        ("schema:isPartOf", R(":meshup")), ("schema:citation", R(":sourceArticle"))]
        + ([("schema:hasPart", R(refs(*[":" + p[0] for p in parts])))] if parts else [])))
    for j, (pk, pt, pd) in enumerate(parts, 1):
        P.append(emit(":" + pk, ["schema:CreativeWork"], [("schema:name", pt), ("schema:description", pd), ("schema:position", R(str(j))),
                                                          ("schema:isPartOf", R(":" + key))]))

CLAIMS = [
    ("claimNoCode", "secGa", "A knowledge graph without extraction code", "Document Intelligence builds a knowledge graph from existing documents without the user writing extraction code."),
    ("claimNoOntology", "secModel", "No upfront ontology design", "The assistant samples the collection to propose the model, so an ontology does not have to be designed first."),
    ("claimReviewMerges", "secResolution", "Similar names are not always the same thing", "Entity resolution merges candidate matches, and its results should be reviewed because similar names do not always denote one entity."),
    ("claimContext", "secModel", "Context improves extraction", "Describing the domain, explaining ambiguous terms and testing with users' questions improves the model and the extraction."),
]
for k, parent, n, d in CLAIMS:
    P.append(emit(":" + k, ["schema:Claim"], [("schema:name", n), ("schema:description", d), ("schema:author", R(":sourceArticle")),
                                              ("schema:isPartOf", R(":" + parent)), ("schema:about", R(":termDocumentIntelligence"))]))
for _k, (_fig, _note) in SECTION_STATS.items():
    P.append("\n:%s schema:alternativeHeadline %s ;\n    schema:disambiguatingDescription %s .\n" % (_k, lit(_fig), lit(_note)))
for parent in sorted({c[1] for c in CLAIMS}):
    P.append("\n:%s schema:hasPart %s .\n" % (parent, ", ".join(":" + c[0] for c in CLAIMS if c[1] == parent)))

for j, (key, title, abstract, parts) in enumerate(MESH, len(SECTIONS) + 1):
    P.append(emit(":" + key, ["schema:CreativeWork"], [("schema:name", title), ("schema:position", R(str(j))), ("schema:abstract", abstract),
                                                       ("schema:isPartOf", R(":meshup")), ("schema:about", R("<@VOICE@>"))]
                  + ([("schema:hasPart", R(refs(*[":" + p[0] for p in parts])))] if parts else [])))
    for k, (pk, pt, pd) in enumerate(parts, 1):
        P.append(emit(":" + pk, ["schema:CreativeWork"], [("schema:name", pt), ("schema:description", pd), ("schema:position", R(str(k))), ("schema:isPartOf", R(":" + key))]))

P.append("\n:rOpalBatch schema:about <@PDF_NV@#article>, <@PDF_TR@#article> .\n:rLlmWiki schema:citation <@POST_BLW@>, <@POST_SLW@> .\n:termBeyondLlmWiki schema:subjectOf <@POST_BLW@> .\n")
P.append("\n:secVoice schema:hasPart :pipelineMap .\n")
P.append(emit(":pipelineMap", ["schema:ItemList"], [("schema:name", "The post's pipeline and its VOICE counterparts"), ("schema:position", R("5")),
                                                    ("schema:isPartOf", R(":secVoice")), ("schema:itemListElement", R(refs(*[":" + m[0] for m in PIPELINE_MAP])))]))
for j, (k, n, d) in enumerate(PIPELINE_MAP, 1):
    P.append(emit(":" + k, ["schema:ListItem"], [("schema:name", n), ("schema:description", d), ("schema:position", R(str(j)))]))

# weblog demos
P.append("\n:secDemos schema:hasPart %s .\n" % ", ".join("<%s%s.html>" % (WEBLOG, d[1]) for d in DEMOS))
for j, (k, stem, title, kind, srcurl, gpath) in enumerate(DEMOS, 1):
    props = [("schema:genre", kind), ("schema:position", R(str(j))),
             ("schema:url", R("<%s%s.html>" % (WEBLOG, stem))), ("schema:isPartOf", R(":secDemos")),
             ("schema:encoding", R("<%s%s>" % (DAVD, gpath)))]
    if srcurl:
        props.append(("schema:isBasedOn", R("<%s>" % srcurl)))
    if WEBLOG + stem + ".html" not in (POST_BLW, POST_SLW):
        props[:0] = [("schema:name", title), ("schema:headline", title)]
    P.append(emit("<%s%s.html>" % (WEBLOG, stem), ["schema:BlogPosting"], props))
    P.append(emit("<%s%s>" % (DAVD, gpath), ["schema:Dataset"], [("schema:name", "Named graph of '%s'" % title), ("schema:encodingFormat", "text/turtle"),
                                                                ("schema:description", "The collection's RDF-Turtle, loaded on URIBurner as a named graph with this IRI; read by Query 1.")]))

# live queries
P.append("\n:secLive schema:hasPart %s .\n" % ", ".join(":" + q[0] for q in LIVE))
for i, (k, lang, name, desc, runfile, sqlname, appex) in enumerate(LIVE, 1):
    text, rows, ms, run, app = run_info(k, lang, runfile, sqlname, appex)
    text = beautify(text)
    props = [("schema:name", "Query %d: %s" % (i, name)), ("schema:description", desc), ("schema:position", R(str(i))),
             ("schema:programmingLanguage", R(LANG_IRI[lang])), ("schema:codeSampleType", "full"), ("schema:text", text),
             ("schema:size", R(str(len(rows)))), ("schema:target", R("<%s>" % (VEC if k == "q7" else ENDPOINT))), ("schema:isPartOf", R(":secLive")),
             ("schema:dateModified", R('"%s"^^xsd:date' % run_date(k)[1])), ("schema:conditionsOfAccess", "Runs anonymously on the public %s SPARQL endpoint." % ("vec.demo.openlinksw.com" if k == "q7" else "URIBurner")),
             ("schema:url", R("<%s>" % run)), ("rdfs:comment", "Returned %d rows on %s." % (len(rows), run_date(k)[0]))]
    if k in ("q2", "q3", "q4"):
        props.append(("schema:about", R("<%s#article>" % (PDF_NV if k == "q2" else PDF_TR))))
    elif k == "q5":
        props.append(("schema:about", R("<%s#article>, <%s#article>" % (PDF_NV, PDF_TR))))
    P.append(emit(":" + k, ["schema:SoftwareSourceCode"], props))

# dimensions
P.append("\n:secDimensions schema:hasPart %s .\n" % ", ".join(":" + d[0] for d in DIMS))
for j, (k, name, desc, rel, tier, a, v, qs) in enumerate(DIMS, 1):
    P.append(emit(":" + k, ["cdx:ComparisonDimension", "schema:CreativeWork"], [
        ("schema:name", name), ("schema:description", desc), ("schema:position", R(str(j))), ("schema:isPartOf", R(":secDimensions")),
        ("schema:citation", R(":sourceArticle")), ("cdx:hasRelation", rel), (":evidenceTier", tier)]
        + ([("schema:isBasedOn", R(refs(*[":" + q for q in qs])))] if qs else [])))
    P.append(emit(":pos_%s_a" % k, ["cdx:Position"], [("schema:name", "Neo4j Document Intelligence on " + name[0].lower() + name[1:]), ("schema:description", a[1]), ("schema:position", R(str(j))),
                                                      ("cdx:ofDimension", R(":" + k)), ("cdx:ofSubject", R(":termDocumentIntelligence")), ("cdx:stance", a[0])]))
    P.append(emit(":pos_%s_v" % k, ["cdx:Position"], [("schema:name", "VOICE on " + name[0].lower() + name[1:]), ("schema:description", v[1]), ("schema:position", R(str(j))),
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
    schema:description "The VOICE module, installed into Virtuoso as a VAD package, that integrates large language models (including a batch mode over folders of documents) and adds an MCP server, OpenAPI functions and an A2A Agent Card."@en ;
    schema:isPartOf <@VOICE@> ;
    schema:hasPart :termOpalBatchMode .

:openlinkAgentSkills a schema:Collection, schema:SoftwareSourceCode ;
    schema:name "OpenLink Agent Skills"@en ;
    schema:url <https://github.com/OpenLinkSoftware/ai-agent-skills> ;
    schema:description "The ai-agent-skills repository: 43 committed skills on 3 December 2026, each a folder with a SKILL.md contract, scripts and templates."@en ;
    schema:numberOfItems 43 ;
    schema:isPartOf <@VOICE@> ;
    schema:hasPart <@KGG@>, <@RIS@>, <@ARM@> .

dbr:Virtuoso_Universal_Server a schema:SoftwareApplication ;
    schema:name "Virtuoso Universal Server"@en ;
    schema:description "OpenLink's multi-model database server: the store for LOAM and for the named graphs, the host of OPAL and of the WebDAV folders the documents sit in."@en ;
    schema:provider dbr:OpenLink_Software ;
    schema:isPartOf <@VOICE@> .
""")

ORGS = [("dbr:Neo4j", "Neo4j", "Graph database company and product; publisher of the post and maker of AuraDB and Document Intelligence."),
        ("dbr:OpenLink_Software", "OpenLink Software", "Maker of Virtuoso and VOICE."),
        ("dbr:Nvidia", "NVIDIA", "Publisher of the technical report turned into a graph by OPAL batch mode here."),
        ("dbr:DigiCert", "DigiCert", "Publisher of The New Trust Architecture for AI whitepaper turned into a graph by OPAL batch mode here."),
        ("dbr:Amazon_S3", "Amazon S3", "A cloud source the post lists for Document Intelligence."),
        ("dbr:Google_Cloud_Storage", "Google Cloud Storage", "A cloud source the post lists for Document Intelligence."),
        ("dbr:Microsoft_Azure", "Microsoft Azure", "Provider of Azure Blob Storage, a cloud source the post lists.")]
for iri, n, d in ORGS:
    P.append(emit(iri, ["schema:Thing"], [("schema:name", n), ("schema:description", d)]))
for iri, n, d in [("dbr:Knowledge_graph", "Knowledge graph", "A graph of entities and relationships; what both approaches produce from documents."),
                  ("dbr:Graph_database", "Graph database", "A database organized around nodes and relationships; AuraDB is one."),
                  ("dbr:PDF", "PDF", "Portable Document Format; a file type both approaches read."),
                  ("dbr:Microsoft_Word", "Microsoft Word", "Word-processing format the post lists as a supported file type."),
                  ("dbr:Record_linkage", "Record linkage", "The general practice of finding records that refer to one entity; the post calls its version entity resolution."),
                  ("dbr:Word_embedding", "Embedding", "A vector representation of text used for similarity search; the post's chunks carry them."),
                  ("dbr:Retrieval-augmented_generation", "Retrieval-augmented generation", "Answering with a language model over retrieved passages; GraphRAG adds graph traversal."),
                  ("dbr:Model_Context_Protocol", "Model Context Protocol", "A protocol for giving agents tools and context; on Neo4j's roadmap and exposed by OPAL."),
                  ("dbr:Large_language_model", "Large language model", "The kind of model both approaches use to read documents and write graph data."),
                  ("dbr:Resource_Description_Framework", "Resource Description Framework", "The W3C data model VOICE writes documents into."),
                  ("dbr:Schema.org", "Schema.org", "The shared vocabulary the VOICE document graphs are named with."),
                  ("dbr:WebDAV", "WebDAV", "The HTTP extension for folders of files; the PDFs and graphs here sit in Virtuoso WebDAV folders.")]:
    P.append(emit(iri, ["schema:DefinedTerm"], [("schema:name", n), ("schema:description", d)]))

P.append(emit(":howto", ["schema:HowTo"], [("schema:name", "How to turn a document collection into a queryable graph with VOICE"),
                                           ("schema:description", "Eight steps drawn from VOICE's documentation and the live examples, not from the Neo4j post: store the documents, run OPAL batch mode or a scheduled skill, load one named graph per document, reuse shared identifiers, validate, query across documents and expose the graphs to agents."),
                                           ("schema:isPartOf", R(":meshup")), ("schema:about", R("<@VOICE@>")), ("schema:step", R(refs(*[":hs%d" % i for i in range(1, len(HOWTO) + 1)])))]))
for i, (n, t) in enumerate(HOWTO, 1):
    P.append(emit(":hs%d" % i, ["schema:HowToStep"], [("schema:name", n), ("schema:text", t), ("schema:position", R(str(i))), ("schema:isPartOf", R(":howto"))]))

qs = [":q%d_faq" % i for i in range(1, len(FAQ) + 1)]
P.append(emit(":faq", ["schema:FAQPage"], [("schema:name", "Neo4j Document Intelligence and VOICE: Frequently Asked Questions"), ("schema:isPartOf", R(":meshup")),
                                           ("schema:mainEntity", R(refs(*qs))), ("schema:hasPart", R(refs(*qs)))]))
for n, (q, a) in enumerate(FAQ, 1):
    P.append(emit(":q%d_faq" % n, ["schema:Question"], [("schema:isPartOf", R(":faq")), ("schema:name", q), ("schema:acceptedAnswer", R(":a%d_faq" % n))]))
    P.append(emit(":a%d_faq" % n, ["schema:Answer"], [("schema:isPartOf", R(":faq")), ("schema:name", "Answer %d: %s" % (n, q)), ("schema:text", a)]))

P.append(emit(":glossary", ["schema:DefinedTermSet"], [("schema:name", "Neo4j Document Intelligence and VOICE: Glossary"), ("schema:isPartOf", R(":meshup")),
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
       .replace("@AUTHORS@", ", ".join(":" + a[0] for a in AUTHORS))
       .replace("@KS@", KS).replace("@VOICE@", VOICE).replace("@LOAM@", LOAM).replace("@ARM@", ARM).replace("@GRAPH@", GRAPH)
       .replace("@KGG@", KGG).replace("@RIS@", RIS).replace("@PDF_NV@", PDF_NV).replace("@PDF_TR@", PDF_TR)
       .replace("@POST_BLW@", POST_BLW).replace("@POST_SLW@", POST_SLW))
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
