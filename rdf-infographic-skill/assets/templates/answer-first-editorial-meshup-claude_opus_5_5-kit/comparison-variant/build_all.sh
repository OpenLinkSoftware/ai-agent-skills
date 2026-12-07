#!/bin/bash
# Rebuild the Turtle, regenerate the HTML from it, post-process, and run both validators.
# Re-run the live queries first with: for q in queries/q*.rq; do python3 -I sparql_run.py "$q" "runs/$(basename "${q%.rq}").json"; done
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; ROOT="$(dirname "$(dirname "$HERE")")"
SKILLS="/Users/kidehen/Documents/Management/Development/ai-agent-skills"
STEM="neo4j-document-intelligence-vs-voice-meshup-claude_opus_5_5-1"
SRC="https://neo4j.com/blog/news/document-intelligence-is-now-generally-available-build-a-knowledge-graph-from-your-documents-in-neo4j-aura/"
TTL="$ROOT/rdf/$STEM.ttl"; HTML="$ROOT/webpages/$STEM.html"
python3 -B "$HERE/build_ttl.py"
python3 -B "$SKILLS/rdf-infographic-skill/scripts/generate_infographic.py" --ttl "$TTL" --output "$HTML" \
  --title "Neo4j Document Intelligence, Read Against VOICE" \
  --description "Neo4j's Document Intelligence general availability read against VOICE: twelve dimensions, two PDFs turned into graphs by OPAL batch mode, eight URIBurner weblog demos, six live queries, and what is not built." \
  --tagline "Documents in, a knowledge graph out: each stage of Neo4j's pipeline set beside VOICE, with ten document graphs queried live on URIBurner." \
  --source-url "$SRC" \
  --source-label "Document Intelligence is now generally available (Neo4j blog, 3 December 2026)" \
  --llm-name "Claude Opus 5.5" --llm-url "https://www.anthropic.com/claude" --agent-env "Claude Code" | tail -2
python3 -B "$HERE/build_md.py"
python3 -B "$HERE/compose.py" "$HTML" "$TTL"
bash "$SKILLS/kg-generator/scripts/validate-kg-compliance.sh" "$TTL" 2>&1 | grep -E "FAIL|Results|COMPLIANCE" || true
python3 -B "$SKILLS/rdf-infographic-skill/scripts/validate-harness-contract.py" "$HTML" --ttl "$TTL" 2>&1 | tail -8
(cd "$HERE" && python3 -B check_acronyms.py "$TTL" "$HTML" "$ROOT/md/$STEM.md")
