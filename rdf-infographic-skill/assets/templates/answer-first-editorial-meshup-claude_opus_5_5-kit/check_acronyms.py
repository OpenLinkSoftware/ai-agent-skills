#!/usr/bin/env python3
"""Gate for preferences.ttl Step 93: in each artifact, the first prose use of every listed acronym is 'Full Term (ACRONYM)'.
Reads the finished Turtle, HTML and Markdown in reading order with the same exclusions the builders use.
usage: check_acronyms.py graph.ttl page.html article.md   (exit 1 on any failure)"""
import html, re, sys
from acronyms import first_uses
sys.path.insert(0, ".")

ttl_path, html_path, md_path = sys.argv[1:4]
PRED = r"(?:schema:description|schema:abstract|schema:text|rdfs:comment|schema:conditionsOfAccess|:evidenceTier|cdx:stance)"

ttl = open(ttl_path, encoding="utf-8").read()
ttl_runs = [m.group(2) for m in re.finditer(r'(' + PRED + r'\s+)("""[\s\S]*?"""|"(?:[^"\\\n]|\\.)*")@en', ttl)]

SKIP = {"script", "style", "pre", "code", "title", "head", "h1", "h2", "h3", "h4", "h5", "h6", "summary", "nav", "button",
        "label", "option", "select", "th", "textarea", "svg"}
html_runs, stack = [], []
for tok in re.split(r"(<[^>]+>)", open(html_path, encoding="utf-8").read()):
    if tok.startswith("<"):
        m = re.match(r"<(/?)([a-zA-Z0-9]+)", tok)
        if m and m.group(2).lower() in SKIP and not tok.endswith("/>"):
            if m.group(1):
                while stack and stack[-1] != m.group(2).lower():
                    stack.pop()
                if stack:
                    stack.pop()
            else:
                stack.append(m.group(2).lower())
    elif not stack and tok.strip():
        html_runs.append(html.unescape(tok))

lines = open(md_path, encoding="utf-8").read().split("\n")
md_runs, fence = [], False
for i, line in enumerate(lines):
    nxt = lines[i + 1] if i + 1 < len(lines) else ""
    if line.startswith("```"):
        fence = not fence
        continue
    if fence or line.startswith("#") or nxt.startswith("|---"):
        continue
    md_runs.append("".join(p for p in re.split(r"(`[^`]*`|\]\([^)]*\))", line) if not (p.startswith("`") or p.startswith("]("))))

fail = False
for name, runs in (("Turtle", ttl_runs), ("HTML", html_runs), ("Markdown", md_runs)):
    seen, bad = first_uses(runs)
    print("%-8s %2d acronyms used, %d first uses not expanded" % (name, len(seen), len(bad)))
    for acr, ctx in bad:
        fail = True
        print("   %s: ...%s..." % (acr, ctx.replace("\n", " ")))
sys.exit(1 if fail else 0)
