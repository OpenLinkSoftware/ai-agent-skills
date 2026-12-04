#!/usr/bin/env python3
"""Acronym expansion on first use (preferences.ttl Step 93, howto/acronym-expansion.ttl), applied per artifact.
Each builder feeds its prose text runs in reading order through one Expander; the first use of each acronym becomes
'Full Term (ACRONYM)', later uses stay bare. Exempt: HTML, HTTP, AI and other everyday acronyms, file names (SKILL.md,
AGENTS.md), code, identifiers, headings and labels (the callers skip those)."""
import re

ACRONYMS = {  # acronym: expansion (expansions may contain other acronyms; those are expanded in turn)
    "VOICE": "Virtuoso Open Interoperable Context Engine",
    "LOAM": "Linked Open Agent Memory",
    "OPAL": "OpenLink AI Layer",
    "RDF": "Resource Description Framework",
    "SPARQL": "SPARQL Protocol and RDF Query Language",
    "SQL": "Structured Query Language",
    "SPASQL": "SPARQL-embedded-in-SQL",
    "IRI": "Internationalized Resource Identifier",
    "SHACL": "Shapes Constraint Language",
    "OWL": "Web Ontology Language",
    "SKOS": "Simple Knowledge Organization System",
    "R2RML": "relational-database-to-RDF Mapping Language",
    "OKF": "Open Knowledge Format",
    "MCP": "Model Context Protocol",
    "A2A": "Agent2Agent",
    "W3C": "World Wide Web Consortium",
    "FOAF": "Friend of a Friend",
    "ODBC": "Open Database Connectivity",
    "JDBC": "Java Database Connectivity",
    "XMLA": "XML for Analysis",
    "ABAC": "Attribute-Based Access Control",
    "ACL": "access control list",
    "GTM": "go-to-market",
    "ARR": "annual recurring revenue",
    "VAD": "Virtuoso Application Distribution",
    "DBMS": "database management system",
    "DAV": "Web Distributed Authoring and Versioning",
    "KG": "knowledge graph",
    "FAQ": "Frequently Asked Questions",
    "CEO": "Chief Executive Officer",
}
PLURAL = {"IRI", "ACL"}
# an acronym must not sit inside a path, IRI, CURIE, file name or code token
_RE = re.compile(r"(?<![\w/.#:@<\-])(" + "|".join(sorted(map(re.escape, ACRONYMS), key=len, reverse=True)) + r")(s?)(?![\w/#>\-])(?!:\S)(?!\.md)")


def self_named(s, start, acr):
    """true where the acronym opens its own expansion, e.g. 'SPARQL Protocol and ... (SPARQL)'"""
    full = ACRONYMS[acr]
    if not full.startswith(acr + " "):
        return False
    head = " ".join(full.split()[:2])
    return s[start:].startswith(head)


class Expander:
    def __init__(self):
        self.seen = set()

    def _expansion(self, acr, plural):
        full = ACRONYMS[acr]
        self.seen.add(acr)
        full = self.text(full)  # expand acronyms inside the expansion (SPARQL contains RDF, SPASQL contains SPARQL and SQL)
        if plural:
            full = re.sub(r"(\w+)$", lambda m: m.group(1) + "s", full)
        return "%s (%s%s)" % (full, acr, "s" if plural else "")

    def text(self, s):
        """expand first uses in one prose text run"""
        out, pos = [], 0
        for m in _RE.finditer(s):
            acr, plural = m.group(1), m.group(2)
            if plural and acr not in PLURAL:
                continue
            if self_named(s, m.start(), acr):  # a self-referencing name (SPARQL Protocol and ...) is not a use
                continue
            already = s[:m.start()].endswith("(") and s[m.end():].startswith(")")
            if already:
                self.seen.add(acr)
                continue
            if acr in self.seen:
                continue
            out.append(s[pos:m.start()])
            out.append(self._expansion(acr, plural))
            pos = m.end()
        out.append(s[pos:])
        return "".join(out)


def first_uses(texts):
    """gate: for each acronym, report whether its first occurrence in the given prose runs is expanded"""
    seen, bad = set(), []
    for s in texts:
        for m in _RE.finditer(s):
            acr, plural = m.group(1), m.group(2)
            if plural and acr not in PLURAL or acr in seen:
                continue
            if self_named(s, m.start(), acr):
                continue
            seen.add(acr)
            if not (s[:m.start()].endswith("(") and s[m.end():].startswith(")")):
                bad.append((acr, s[max(0, m.start() - 50):m.end() + 30]))
    return seen, bad
