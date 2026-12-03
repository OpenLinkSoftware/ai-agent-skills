#!/usr/bin/env python3
"""Disposable ECDSA chain, cross-engine S/MIME, profile and TLS client tests.

The local verifier understands the JSON Web Key extension; it does not establish
compatibility with deployed, potentially RSA-only WebID-TLS services or mail UIs.
"""
import json
import os
from pathlib import Path
import ssl
import subprocess
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from datetime import datetime, timedelta, timezone
from urllib.request import urlopen

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
from rdflib import Graph, Namespace, URIRef

import test_certificate_generation as baseline
SCRIPT = baseline.SCRIPT
from validate_profiles import validate


class ECDSA(unittest.TestCase):
    setUp = baseline.Certificates.setUp
    generate = baseline.Certificates.generate

    def full(self, kind, style='default', webid='https://example.invalid/identity/index.html#netid', base='https://example.invalid/identity/'):
        out = self.root/(kind+'-'+style)
        run = subprocess.run(['bash', str(SCRIPT.with_name('generate_identity.sh')), '-n', 'Disposable EC Test',
                              '-w', webid, '-e', 'alice@example.invalid', '-V', '7', '-K', kind,
                              '-T', style, '-b', base, '-d', str(out)], env={**os.environ, 'YOUID_P12_PASSWORD': 'test-secret'},
                             capture_output=True, text=True, timeout=45)
        self.assertEqual(run.returncode, 0, run.stdout[-1800:]+run.stderr)
        self.assertIn('Basic WebID Test: PASS', run.stdout)
        return out

    def test_companion_ca_and_cross_engine_smime(self):
        engines = [os.environ.get('YOUID_OPENSSL', 'openssl')]
        # Optional independently installed crypto engine, not a machine-specific path.
        if os.environ.get('YOUID_INTEROP_OPENSSL'):
            engines.append(os.environ['YOUID_INTEROP_OPENSSL'])
        for kind, curve, digest in [('ecdsa-p256', 'secp256r1', 'sha256'), ('ecdsa-p384', 'secp384r1', 'sha384')]:
            with self.subTest(key_type=kind):
                out = self.generate(kind, 'alice@example.invalid', '--key-type', kind)
                key, leaf, chain = pkcs12.load_key_and_certificates((out/'cert.p12').read_bytes(), b'test-secret')
                ca_key, ca, _ = pkcs12.load_key_and_certificates((out/'ca.p12').read_bytes(), b'test-secret')
                self.assertIsInstance(key, ec.EllipticCurvePrivateKey)
                self.assertEqual(key.curve.name, curve)
                self.assertEqual(ca_key.curve.name, curve)
                self.assertEqual(leaf.signature_hash_algorithm.name, digest)
                self.assertEqual(ca.signature_hash_algorithm.name, digest)
                self.assertNotEqual(key.private_numbers().private_value, ca_key.private_numbers().private_value)
                usage = leaf.extensions.get_extension_for_class(x509.KeyUsage).value
                self.assertTrue(usage.digital_signature)
                self.assertFalse(usage.key_encipherment)
                self.assertFalse(usage.key_agreement)
                keyfile = out/'test-only-key.pem'
                keyfile.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
                keyfile.chmod(0o600)
                body = b'Content-Type: text/plain\r\n\r\nDisposable ECDSA interoperability test.\r\n'
                for signer in engines:
                    signed = subprocess.run([signer, 'smime', '-sign', '-md', digest, '-signer', str(out/'cert.pem'), '-inkey', str(keyfile), '-certfile', str(out/'ca.pem')], input=body, capture_output=True, check=True).stdout
                    for verifier in engines:
                        checked = subprocess.run([verifier, 'smime', '-verify', '-CAfile', str(out/'ca.pem')], input=signed, capture_output=True, check=True)
                        self.assertEqual(checked.stdout, body)
                        bad = signed.replace(b'Disposable ECDSA', b'Tampered!! ECDSA', 1)
                        self.assertNotEqual(subprocess.run([verifier, 'smime', '-verify', '-CAfile', str(out/'ca.pem')], input=bad, capture_output=True).returncode, 0)
                # Cross-algorithm issuing CA: the issuer determines certificate signature hash.
                mixed = self.generate(kind+'-mixed', 'alice@example.invalid', '--key-type', 'rsa', '--mode', 'local-ca', '--ca-p12', str(out/'ca.p12'), '--ca-password-file', str(self.password_file()))
                issued = x509.load_pem_x509_certificate((mixed/'cert.pem').read_bytes())
                issued.verify_directly_issued_by(ca)
                self.assertEqual(issued.signature_hash_algorithm.name, digest)

    def password_file(self):
        path = self.root/'test-password'
        path.write_text('test-secret')
        path.chmod(0o600)
        return path

    def test_profiles_all_styles_and_tampering(self):
        for kind in ('ecdsa-p256', 'ecdsa-p384'):
            for style in ('default', 'premium', 'dark'):
                with self.subTest(key_type=kind, style=style):
                    out = self.full(kind, style)
                    self.assertIn('PASS', validate(out))
                    self.assertFalse('RSA Public Key' in (out/'index.html').read_text(), 'EC card contains an RSA label')
                    path = out/'profile.jsonld'
                    original = path.read_text()
                    data = json.loads(original)
                    key = next(n for n in data['@graph'] if 'sec:publicKeyJwk' in n)
                    key['sec:publicKeyJwk']['@value']['crv'] = 'P-384' if kind.endswith('256') else 'P-256'
                    path.write_text(json.dumps(data))
                    with self.assertRaisesRegex(AssertionError, 'JWK differs'):
                        validate(out)
                    path.write_text(original)
                    metadata = out/'cert_data.json'
                    data = json.loads(metadata.read_text())
                    data['public_key_jwk']['x'] = 'wrong-coordinate'
                    metadata.write_text(json.dumps(data))
                    run = subprocess.run(['python3', str(SCRIPT.with_name('validate_credentials.py')), str(out)], env={**os.environ, 'YOUID_P12_PASSWORD': 'test-secret'}, capture_output=True)
                    self.assertNotEqual(run.returncode, 0)

    def test_tls_client_and_profile_binding(self):
        for kind in ('ecdsa-p256', 'ecdsa-p384'):
            with self.subTest(key_type=kind):
                files = {}
                class Profile(BaseHTTPRequestHandler):
                    def log_message(self, *args): pass
                    def do_GET(self):
                        self.send_response(200); self.end_headers(); self.wfile.write(files['profile'])
                http = HTTPServer(('127.0.0.1', 0), Profile)
                self.addCleanup(http.server_close)
                thread = threading.Thread(target=http.serve_forever, daemon=True); thread.start()
                self.addCleanup(http.shutdown)
                webid = f'http://127.0.0.1:{http.server_port}/profile.ttl#identity'
                out = self.full(kind, webid=webid, base=f'http://127.0.0.1:{http.server_port}/')
                files['profile'] = (out/'profile.ttl').read_bytes()
                key, cert, _ = pkcs12.load_key_and_certificates((out/'cert.p12').read_bytes(), b'test-secret')
                client_key = out/'test-only-client.pem'
                client_key.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
                client_key.chmod(0o600)
                server_key = ec.generate_private_key(ec.SECP256R1())
                subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'localhost')])
                now = datetime.now(timezone.utc)
                server_cert = (x509.CertificateBuilder().subject_name(subject).issuer_name(subject).public_key(server_key.public_key())
                               .serial_number(x509.random_serial_number()).not_valid_before(now-timedelta(minutes=1)).not_valid_after(now+timedelta(days=1))
                               .add_extension(x509.SubjectAlternativeName([x509.DNSName('localhost')]), False)
                               .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), False).sign(server_key, hashes.SHA256()))
                server_pem, server_priv = out/'test-server.crt', out/'test-server.key'
                server_pem.write_bytes(server_cert.public_bytes(serialization.Encoding.PEM))
                server_priv.write_bytes(server_key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
                server_priv.chmod(0o600)
                class Verifier(BaseHTTPRequestHandler):
                    def log_message(self, *args): pass
                    def do_GET(self):
                        from public_key import describe
                        peer = x509.load_der_x509_certificate(self.connection.getpeercert(binary_form=True))
                        identity = peer.extensions.get_extension_for_class(x509.SubjectAlternativeName).value.get_values_for_type(x509.UniformResourceIdentifier)[0]
                        with urlopen(identity.split('#')[0], timeout=5) as response:
                            graph = Graph().parse(data=response.read(), format='turtle')
                        cert_ns = Namespace('http://www.w3.org/ns/auth/cert#')
                        sec = Namespace('https://w3id.org/security#')
                        matched = any(json.loads(str(value)) == describe(peer.public_key())['public_key_jwk'] for node in graph.objects(URIRef(identity), cert_ns.key) for value in graph.objects(node, sec.publicKeyJwk))
                        self.send_response(200 if matched else 403); self.end_headers(); self.wfile.write(identity.encode() if matched else b'key mismatch')
                https = HTTPServer(('127.0.0.1', 0), Verifier)
                ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                ctx.load_cert_chain(server_pem, server_priv)
                ctx.load_verify_locations(out/'ca.pem'); ctx.verify_mode = ssl.CERT_REQUIRED
                https.socket = ctx.wrap_socket(https.socket, server_side=True)
                threading.Thread(target=https.serve_forever, daemon=True).start()
                self.addCleanup(https.server_close); self.addCleanup(https.shutdown)
                client = ssl.create_default_context(cafile=str(server_pem))
                client.load_cert_chain(out/'cert.pem', client_key)
                for version in (ssl.TLSVersion.TLSv1_2, ssl.TLSVersion.TLSv1_3):
                    client.minimum_version = client.maximum_version = version
                    with urlopen(f'https://localhost:{https.server_port}/', context=client, timeout=5) as response:
                        self.assertEqual(response.read().decode(), webid)
                files['profile'] = files['profile'].replace(b'"crv":', b'"wrong":') if b'"crv":' in files['profile'] else files['profile'].replace(b'P-256', b'P-999').replace(b'P-384', b'P-999')
                from urllib.error import HTTPError
                with self.assertRaises(HTTPError) as caught:
                    urlopen(f'https://localhost:{https.server_port}/', context=client, timeout=5)
                self.assertEqual(caught.exception.code, 403)
                caught.exception.close()

    def test_invalid_algorithm_and_acme_refusal(self):
        self.generate('unknown', '', '--key-type', 'ec-invalid', ok=False)
        self.generate('acme', '', '--key-type', 'ecdsa-p256', '--mode', 'letsencrypt', ok=False)


if __name__ == '__main__':
    unittest.main()
