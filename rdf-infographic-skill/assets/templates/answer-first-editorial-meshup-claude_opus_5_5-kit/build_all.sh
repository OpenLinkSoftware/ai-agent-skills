#!/bin/bash
# Rebuild the Turtle, regenerate the HTML from it, compose the editorial page, and run both validators.
# Re-run the live queries first with: for q in queries/q*.rq; do python3 -I sparql_run.py "$q" "runs/$(basename "${q%.rq}").json" https://demo.openlinksw.com/sparql; done
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; ROOT="$(dirname "$(dirname "$HERE")")"
SKILLS="/Users/kidehen/Documents/Management/Development/ai-agent-skills"
STEM="euclid-moats-systems-of-action-voice-loam-meshup-claude_opus_5_5-1"
SRC="https://insights.euclid.vc/p/dude-who-moved-my-moat"
TTL="$ROOT/rdf/$STEM.ttl"; HTML="$ROOT/webpages/$STEM.html"
python3 -B "$HERE/build_ttl.py"
python3 -B "$SKILLS/rdf-infographic-skill/scripts/generate_infographic.py" --ttl "$TTL" --output "$HTML" \
  --title "Who Moved the Moat? Systems of Action with VOICE and LOAM" \
  --description "Euclid's revisit of its Vertical AI moats, read with VOICE and LOAM: live context over records held in place, knowledge kept as linked rules, outputs beside outcomes, seven live queries and LOAM's own public record." \
  --tagline "Static moats are draining. What a System of Action needs to capture value instead, and how VOICE and LOAM supply it." \
  --source-url "$SRC" \
  --source-label "Dude, Who Moved My Moat? (Euclid, The Verticalist, 3 December 2026)" \
  --llm-name "Claude Opus 5.5" --llm-url "https://www.anthropic.com/claude" --agent-env "Claude Code" | tail -2
python3 -B "$HERE/build_md.py"
python3 -B "$HERE/compose.py" "$HTML" "$TTL"
bash "$SKILLS/kg-generator/scripts/validate-kg-compliance.sh" "$TTL" 2>&1 | grep -E "FAIL|Results|COMPLIANCE" || true
python3 -B "$SKILLS/rdf-infographic-skill/scripts/validate-harness-contract.py" "$HTML" --ttl "$TTL" 2>&1 | tail -8
(cd "$HERE" && python3 -B check_acronyms.py "$TTL" "$HTML" "$ROOT/md/$STEM.md")
