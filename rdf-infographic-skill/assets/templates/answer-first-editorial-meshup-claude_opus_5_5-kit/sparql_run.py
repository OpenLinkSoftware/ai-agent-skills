#!/usr/bin/env python3
"""Run a SPARQL query file anonymously on linkeddata.uriburner.com (via curl) and save query, vars, rows, ms and the run link.
usage: sparql_run.py query.rq out.json [endpoint]"""
import json, sys, time, subprocess, urllib.parse as up, datetime
E = "https://linkeddata.uriburner.com/sparql"
qf, out = sys.argv[1:3]
if len(sys.argv) > 3:
    E = sys.argv[3]
q = open(qf, encoding="utf-8").read().strip()
t = time.time()
raw = subprocess.run(["curl", "-s", "-m", "120", "-G", E, "--data-urlencode", "query=" + q, "--data-urlencode", "timeout=60000",
                      "-H", "Accept: application/sparql-results+json"], capture_output=True, check=True).stdout
ms = int((time.time() - t) * 1000)
try:
    d = json.loads(raw)
except ValueError:
    sys.exit("not JSON: " + raw[:600].decode("utf-8", "replace"))
vars_ = d["head"]["vars"]; rows = d["results"]["bindings"]
run = E + "?default-graph-uri=&query=" + up.quote(q, safe="") + "&format=" + up.quote("text/x-html+tr", safe="") + "&timeout=0"
json.dump({"query": q, "endpoint": E, "ran": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
           "result": {"vars": vars_, "rows": rows, "ms": ms}, "links": [["Open in the SPARQL endpoint", run]]}, open(out, "w"), indent=1)
print(out, len(rows), "rows", ms, "ms")
