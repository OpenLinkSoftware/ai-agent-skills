#!/usr/bin/env python3
"""Validate generated Managed Service offer Turtle files against SHACL shapes. Exits 0=PASS, 1=FAIL."""
import argparse, sys, os
import rdflib
from pyshacl import validate

SHACL_DIR = os.path.join(os.path.dirname(__file__), "..", "shacl")

def load_graph(path):
    g = rdflib.Graph()
    try:
        g.parse(path, format="turtle")
    except Exception as e:
        print(f"SYNTAX FAIL: {path} - {e}", file=sys.stderr)
        sys.exit(1)
    return g

def main():
    parser = argparse.ArgumentParser(description="Validate Managed Service offer Turtle files with SHACL shapes.")
    parser.add_argument("offer_file")
    parser.add_argument("--shacl-dir", default=SHACL_DIR)
    args = parser.parse_args()

    print(f"Parsing: {args.offer_file}")
    data_g = load_graph(args.offer_file)
    print(f"  OK - {len(data_g)} triples")

    shape_file = os.path.join(args.shacl_dir, "managed-service-offer-shape.ttl")
    sg = rdflib.Graph()
    sg.parse(shape_file, format="turtle")

    conforms, rg, rt = validate(data_g, shacl_graph=sg, inference="rdfs", abort_on_first=False, meta_shacl=False)
    vc = int(next(iter(rg.query("SELECT (COUNT(?v) as ?c) WHERE { ?v a sh:ValidationResult }")))[0])

    if conforms:
        print(f"  SHACL PASS - {vc} violations")
        sys.exit(0)
    else:
        print(f"  SHACL FAIL - {vc} violation(s):", file=sys.stderr)
        print(rt, file=sys.stderr)
        sys.exit(1)

if __name__ == "__main__":
    main()
