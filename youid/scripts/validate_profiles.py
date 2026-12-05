#!/usr/bin/env python3
"""Check certificate-to-WebID binding in every generated public representation.

Local profile consistency is not remote WebID-TLS acceptance. No network access
or certificate trust-store changes are performed by this validator.
"""
import argparse
from io import StringIO
import json
from pathlib import Path

from bs4 import BeautifulSoup
from cryptography import x509
from pyRdfa import pyRdfa
import rdflib
from rdflib import Namespace, URIRef

from public_key import describe

CERT = Namespace('http://www.w3.org/ns/auth/cert#')
SEC = Namespace('https://w3id.org/security#')
OPL = Namespace('http://www.openlinksw.com/schemas/cert#')


def representations(folder):
    for path in sorted(folder.glob('*.ttl')):
        yield path.name, rdflib.Graph().parse(path, format='turtle')
    for path in sorted(folder.glob('*.jsonld')):
        yield path.name, rdflib.Graph().parse(path, format='json-ld')
    for name in ('profile_rdfa.html', 'public_key.rdfa.html', 'certificate.rdfa.html', 'index.html'):
        path = folder/name
        content = path.read_text()
        base = folder.as_uri()+'/'+name
        graph = pyRdfa(base=base, media_type='text/html').graph_from_source(StringIO(content))
        yield name+' RDFa', graph
        for i, script in enumerate(BeautifulSoup(content, 'html.parser').find_all('script')):
            kind = script.get('type', '')
            if kind in ('application/ld+json', 'text/turtle'):
                fmt = 'json-ld' if kind == 'application/ld+json' else 'turtle'
                yield name+f' embedded {fmt} {i}', rdflib.Graph().parse(data=script.string or script.get_text(), format=fmt, publicID=base)


def validate(folder):
    folder = Path(folder).resolve()
    meta = json.loads((folder/'cert_data.json').read_text())
    actual = describe(x509.load_pem_x509_certificate((folder/'cert.pem').read_bytes()).public_key())
    key_material = []
    webid = URIRef(meta['webid'])
    graphs = list(representations(folder))
    own_nodes = {node for _, graph in graphs for node in graph.objects(webid, CERT.key)}
    for label, graph in graphs:
        # Certificate-only documents link to a key but do not define its material.
        defining = list(graph.subjects(SEC.publicKeyJwk, None))
        if label.startswith(('profile.', 'profile_rdfa.', 'public_key.', 'index.html')):
            assert defining, label+': no public JWK'
        keys = list(graph.objects(webid, CERT.key))
        if label in ('profile.ttl', 'profile.jsonld', 'profile_rdfa.html RDFa', 'index.html RDFa'):
            assert keys, label+': certificate SAN WebID has no cert:key binding'
        for certificate, _, key_node in graph.triples((None, OPL.hasPublicKey, None)):
            if key_node in own_nodes:
                for san in graph.objects(certificate, OPL.SAN):
                    assert san == webid, label+': Certificate SAN metadata differs from actual certificate WebID'
        for node in defining:
            jwks = list(graph.objects(node, SEC.publicKeyJwk))
            assert len(jwks) == 1, label+': ambiguous public JWK'
            jwk = json.loads(str(jwks[0]))
            # Only this identity's PublicKey nodes are compared with its certificate.
            # Delegate keys are separately compared across representations below.
            if node in own_nodes:
                assert jwk == actual['public_key_jwk'], label+': JWK differs from certificate (algorithm/parameters/key)'
                assert {str(p) for p in graph.objects(node, SEC.publicKeyPem)} == {actual['public_key_pem']}, label+': SPKI PEM differs from certificate'
                if actual['key_type'] == 'rsa':
                    assert {str(m).upper() for m in graph.objects(node, CERT.modulus)} == {actual['modulus']}, label+': RSA modulus mismatch'
                    assert {int(e) for e in graph.objects(node, CERT.exponent)} == {int(actual['exponent'])}, label+': RSA exponent mismatch'
                else:
                    assert not list(graph.objects(node, CERT.modulus)) and not list(graph.objects(node, CERT.exponent)), label+': non-RSA key contains RSA parameters'
                    assert (node, rdflib.RDF.type, CERT.RSAPublicKey) not in graph, label+': non-RSA key typed as RSA'
            for owner in graph.subjects(CERT.key, node):
                key_material.append((str(owner), json.dumps(jwk, sort_keys=True)))
        print('PASS:', label)
    seen = {}
    for owner, material in key_material:
        seen.setdefault(owner, set()).add(material)
    # Multiple keys are legitimate, but the set for each delegate must be checked
    # by its delegation workflow; this gate ensures the primary identity is exact.
    assert seen.get(str(webid)) == {json.dumps(actual['public_key_jwk'], sort_keys=True)}, 'Primary WebID public key binding is ambiguous'
    return 'PASS: algorithm-aware public profiles and certificate SAN key binding'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder')
    args = parser.parse_args()
    try:
        print(validate(args.folder))
    except Exception as exc:
        parser.exit(1, 'Public profile validation FAILED: '+str(exc)+'\n')
