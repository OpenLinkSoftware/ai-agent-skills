#!/usr/bin/env python3
"""Offline behavioral checks; all identities and keys are disposable."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, quote
from datetime import datetime, timedelta, timezone
from cryptography import x509
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID

SCRIPT = Path(__file__).with_name('generate_certificate.sh')


class Certificates(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='youid-test-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def generate(self, name='email', email='alice@example.invalid', *extra, ok=True):
        out = self.root / name
        cmd = ['bash', str(SCRIPT), '--common-name', 'Alice Test', '--webid',
               'https://example.invalid/alice#me', '--output-dir', str(out)]
        if email:
            cmd += ['--email', email]
        if '--validity-days' not in extra and '--validity-months' not in extra:
            cmd += ['--validity-days', '365']
        result = subprocess.run(cmd + list(extra), capture_output=True, text=True,
                                env={**os.environ, 'YOUID_P12_PASSWORD': 'test-secret', 'TZ': 'America/New_York'}, timeout=35)
        self.assertNotIn('test-secret', result.stdout + result.stderr)
        self.assertEqual(result.returncode == 0, ok, result.stdout + result.stderr)
        if ok:
            checked = subprocess.run(['python3', str(SCRIPT.with_name('validate_credentials.py')), str(out)],
                                     capture_output=True, text=True,
                                     env={**os.environ, 'YOUID_P12_PASSWORD': 'test-secret'}, timeout=15)
            self.assertEqual(checked.returncode, 0, checked.stdout + checked.stderr)
            certificate = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
            metadata = json.loads((out/'cert_data.json').read_text())
            self.assertEqual(metadata['date_before'], certificate.not_valid_before_utc.strftime('%Y-%m-%dT%H:%M:%SZ'))
            self.assertEqual(metadata['date_after'], certificate.not_valid_after_utc.strftime('%Y-%m-%dT%H:%M:%SZ'))
        return out

    def test_email_ca_chain_and_smime(self):
        out = self.generate()
        leaf = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
        ca = x509.load_pem_x509_certificate((out/'ca.pem').read_bytes())
        leaf.verify_directly_issued_by(ca)
        self.assertNotEqual(leaf.subject, leaf.issuer)
        self.assertFalse(leaf.extensions.get_extension_for_class(x509.BasicConstraints).value.ca)
        self.assertTrue(ca.extensions.get_extension_for_class(x509.BasicConstraints).value.ca)
        self.assertTrue(ca.extensions.get_extension_for_class(x509.KeyUsage).value.key_cert_sign)
        eku = leaf.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
        self.assertIn(ExtendedKeyUsageOID.EMAIL_PROTECTION, eku)
        self.assertIn(ExtendedKeyUsageOID.CLIENT_AUTH, eku)
        san = leaf.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
        self.assertIn('alice@example.invalid', san.get_values_for_type(x509.RFC822Name))
        self.assertIn('https://example.invalid/alice#me', san.get_values_for_type(x509.UniformResourceIdentifier))
        self.assertEqual((leaf.not_valid_after_utc-leaf.not_valid_before_utc).days, 365)
        key, cert, chain = pkcs12.load_key_and_certificates((out/'cert.p12').read_bytes(), b'test-secret')
        self.assertEqual(key.public_key().public_numbers(), cert.public_key().public_numbers())
        self.assertEqual(len(chain), 1)
        ca_key, ca_cert, _ = pkcs12.load_key_and_certificates((out/'ca.p12').read_bytes(), b'test-secret')
        self.assertEqual(ca_key.public_key().public_numbers(), ca_cert.public_key().public_numbers())
        self.assertNotEqual(key.public_key().public_numbers(), ca_key.public_key().public_numbers())
        for filename in ['cert.p12', 'ca.p12']:
            self.assertEqual((out/filename).stat().st_mode & 0o077, 0)
        subprocess.run(['openssl', 'verify', '-purpose', 'smimesign', '-CAfile', str(out/'ca.pem'), str(out/'cert.pem')], check=True, capture_output=True)
        # A real signed MIME round trip, verified with the generated CA as trust anchor.
        keyfile = out/'test-only-key.pem'
        keyfile.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
        message = b'Content-Type: text/plain\r\n\r\nDisposable S/MIME test.\r\n'
        signed = subprocess.run(['openssl', 'smime', '-sign', '-signer', str(out/'cert.pem'), '-inkey', str(keyfile), '-certfile', str(out/'ca.pem')], input=message, capture_output=True, check=True).stdout
        checked = subprocess.run(['openssl', 'smime', '-verify', '-CAfile', str(out/'ca.pem')], input=signed, capture_output=True, check=True)
        self.assertEqual(checked.stdout, message)
        tampered = signed.replace(b'Disposable S/MIME test.', b'Altered S/MIME test.')
        self.assertNotEqual(subprocess.run(['openssl', 'smime', '-verify', '-CAfile', str(out/'ca.pem')], input=tampered, capture_output=True).returncode, 0)

    def test_without_email_and_ed25519(self):
        for kind in ['rsa', 'ed25519']:
            out = self.generate(kind, '', '--key-type', kind)
            cert = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
            cert.verify_directly_issued_by(cert)
            self.assertFalse((out/'ca.p12').exists())

    def test_explicit_validity_and_direct_mode(self):
        out = self.generate('year', 'alice@example.invalid', '--validity-days', '365')
        for filename in ['cert.pem', 'ca.pem']:
            c = x509.load_pem_x509_certificate((out/filename).read_bytes())
            self.assertEqual((c.not_valid_after_utc-c.not_valid_before_utc).days, 365)
        direct = self.generate('direct', 'alice@example.invalid', '--mode', 'direct-self-signed')
        c = x509.load_pem_x509_certificate((direct/'cert.pem').read_bytes())
        c.verify_directly_issued_by(c)
        self.assertFalse((direct/'ca.pem').exists())

    def test_duration_required_and_calendar_months(self):
        run = subprocess.run(['bash', str(SCRIPT), '--common-name', 'Alice',
                              '--webid', 'https://example.invalid/alice#me',
                              '--output-dir', str(self.root/'missing')], capture_output=True, text=True)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn('elicit', run.stderr)
        self.assertFalse((self.root/'missing'/'cert.pem').exists())
        out = self.generate('months', 'alice@example.invalid', '--validity-months', '12')
        for name in ['cert.pem', 'ca.pem']:
            c = x509.load_pem_x509_certificate((out/name).read_bytes())
            start, end = c.not_valid_before_utc, c.not_valid_after_utc
            self.assertEqual(end.year, start.year+1)
            self.assertEqual((end.month, end.day), (start.month, start.day))

    def test_existing_local_ca_and_bad_password(self):
        issuer = self.generate('issuer')
        password = self.root/'password.txt'
        password.write_text('test-secret\n')
        out = self.generate('issued', 'alice@example.invalid', '--mode', 'local-ca', '--ca-p12', str(issuer/'ca.p12'), '--ca-password-file', str(password))
        ca = x509.load_pem_x509_certificate((issuer/'ca.pem').read_bytes())
        leaf = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
        leaf.verify_directly_issued_by(ca)
        self.assertFalse((out/'ca.p12').exists(), 'Never copy an existing issuer private key into a subject bundle')
        self.assertLessEqual(leaf.not_valid_after_utc, ca.not_valid_after_utc)
        self.generate('not-a-ca', 'alice@example.invalid', '--mode', 'local-ca', '--ca-p12', str(issuer/'cert.p12'), '--ca-password-file', str(password), ok=False)
        password.write_text('wrong\n')
        bad = self.generate('bad', 'alice@example.invalid', '--mode', 'local-ca', '--ca-p12', str(issuer/'ca.p12'), '--ca-password-file', str(password), ok=False)
        self.assertFalse((bad/'cert.p12').exists())

    def test_fail_closed_on_overwrite_and_invalid_days(self):
        out = self.generate()
        original = (out/'cert.pem').read_bytes()
        self.generate(ok=False)
        self.assertEqual((out/'cert.pem').read_bytes(), original)
        self.generate('invalid', '', '--validity-days', '0', ok=False)
        stale = self.root/'stale'
        stale.mkdir()
        (stale/'key.pem').write_text('unrelated existing key')
        self.generate('stale', '', ok=False)
        self.assertEqual((stale/'key.pem').read_text(), 'unrelated existing key')
        self.assertFalse((stale/'cert.p12').exists())

    def test_full_identity_workflow(self):
        from rdflib import Graph
        out = self.root/'full'
        run = subprocess.run(['bash', str(SCRIPT.with_name('generate_identity.sh')),
                              '-n', 'Alice Example', '-w', 'https://example.invalid/alice#me',
                              '-e', 'alice@example.invalid', '-V', '90',
                              '-b', 'https://example.invalid/identity/', '-d', str(out)],
                             capture_output=True, text=True, timeout=45,
                             env={**os.environ, 'YOUID_P12_PASSWORD': 'test-secret'})
        self.assertEqual(run.returncode, 0, run.stdout[-1500:] + run.stderr)
        self.assertNotIn('test-secret', run.stdout+run.stderr)
        for suffix, fmt in [('ttl', 'turtle'), ('jsonld', 'json-ld')]:
            paths = list(out.glob('*.'+suffix))
            self.assertEqual(len(paths), 3)
            for path in paths:
                Graph().parse(path, format=fmt)
        self.assertIn('https://example.invalid/identity/ca.pem', (out/'profile.ttl').read_text())
        self.assertTrue((out/'ca.p12').is_file())
        for name in ['index.html', 'profile_rdfa.html', 'certificate.rdfa.html', 'public_key.rdfa.html', 'vcard.vcf', 'style.css']:
            self.assertTrue((out/name).is_file(), name)
        self.assertIn('Basic WebID Test: PASS', run.stdout)

    def test_csr_service_contract_and_wrong_key(self):
        issuer = self.generate('service-issuer')
        ca_key, ca, _ = pkcs12.load_key_and_certificates((issuer/'ca.p12').read_bytes(), b'test-secret')
        calls = []
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                form = parse_qs(self.rfile.read(int(self.headers['Content-Length'])).decode())
                calls.append(form['cip'][0])
                csr = x509.load_pem_x509_csr(form['csr'][0].encode())
                self.server.test_case.assertTrue(csr.is_signature_valid)
                # Issuance happens after the request starts, sometimes in the next second.
                time.sleep(1.1)
                now = datetime.now(timezone.utc)
                builder = (x509.CertificateBuilder().subject_name(csr.subject).issuer_name(ca.subject)
                           .public_key(ca.public_key() if self.path == '/wrong-key' else csr.public_key())
                           .serial_number(x509.random_serial_number()).not_valid_before(now)
                           .not_valid_after(now+timedelta(days=10)))
                for ext in csr.extensions:
                    builder = builder.add_extension(ext.value, ext.critical)
                cert = builder.sign(ca_key, hashes.SHA512())
                result = {'retcode': '0', 'data': quote(cert.public_bytes(serialization.Encoding.PEM).decode()),
                          'ca_data': quote(ca.public_bytes(serialization.Encoding.PEM).decode())}
                payload = json.dumps(result).encode()
                self.send_response(200)
                self.end_headers()
                self.wfile.write(payload)
        server = HTTPServer(('127.0.0.1', 0), Handler)
        server.test_case = self
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = 'http://127.0.0.1:'+str(server.server_port)
            for kind in ['rsa', 'ecdsa-p256', 'ecdsa-p384']:
                out = self.generate('service-'+kind, 'alice@example.invalid', '--key-type', kind, '--mode', 'local-ca', '--ca-url', url+'/sign')
                cert = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
                cert.verify_directly_issued_by(ca)
            bad = self.generate('wrong-key', 'alice@example.invalid', '--mode', 'local-ca', '--ca-url', url+'/wrong-key', ok=False)
            self.assertFalse((bad/'cert.p12').exists())
            self.assertEqual(calls, ['sha256']*4)
        finally:
            server.shutdown()
            server.server_close()
            thread.join()


if __name__ == '__main__':
    unittest.main()
