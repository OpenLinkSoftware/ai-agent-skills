#!/usr/bin/env python3
"""Disposable ML-DSA credentials, public profiles, CMS and TLS interoperability.

No mail is submitted and no profiles are published by this test suite.
Select an ML-DSA-capable executable with YOUID_OPENSSL (OpenSSL 3.6+).
"""
import base64
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import ssl
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.request import urlopen
from urllib.error import URLError

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.serialization import pkcs7
from cryptography.x509.oid import NameOID, ExtendedKeyUsageOID

from credential_crypto import load_bundle, openssl, require_mldsa
from public_key import describe
from http_signature import load_p12
from validate_credentials import validate as validate_credentials
from validate_profiles import validate as validate_profiles

SCRIPT = Path(__file__).with_name('generate_identity.sh')


class MLDSA(unittest.TestCase):
    def setUp(self):
        require_mldsa()
        self.tmp = tempfile.TemporaryDirectory(prefix='youid-mldsa-test-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.password = b'disposable-test-password'
        self.env = {**os.environ, 'YOUID_P12_PASSWORD': self.password.decode()}

    def generate(self, kind, style='default', extra=()):
        out = self.root/(kind+'-'+style)
        run = subprocess.run(['bash', str(SCRIPT), '-n', 'Disposable PQ Test', '-w', 'https://example.invalid/pq/index.html#netid',
                              '-e', 'interop@example.invalid', '-L', '1', '-K', kind, '-T', style,
                              '-b', 'https://example.invalid/pq/', '-d', str(out), *extra],
                             env=self.env, capture_output=True, text=True, timeout=60)
        self.assertEqual(run.returncode, 0, run.stdout[-1600:]+run.stderr)
        self.assertNotIn(self.password.decode(), run.stdout+run.stderr)
        return out

    def test_all_parameter_sets_bundles_profiles_cms(self):
        for size, length, category, style in [('44', 1312, 2, 'default'), ('65', 1952, 3, 'premium'), ('87', 2592, 5, 'dark')]:
            with self.subTest(parameter_set=size):
                out = self.generate('ml-dsa-'+size, style)
                key, leaf, chain = load_bundle((out/'cert.p12').read_bytes(), self.password)
                ca_key, ca, _ = load_bundle((out/'ca.p12').read_bytes(), self.password)
                self.assertIn('PASS', validate_credentials(out, self.password))
                self.assertIn('PASS', validate_profiles(out))
                self.assertIsNone(leaf.signature_hash_algorithm)
                self.assertEqual(leaf.signature_algorithm_oid.dotted_string, '2.16.840.1.101.3.4.3.'+{'44':'17','65':'18','87':'19'}[size])
                self.assertEqual(leaf.signature_algorithm_oid, ca.signature_algorithm_oid)
                leaf.verify_directly_issued_by(ca); ca.verify_directly_issued_by(ca)
                self.assertNotEqual(key.public_key().public_bytes_raw(), ca_key.public_key().public_bytes_raw())
                meta = json.loads((out/'cert_data.json').read_text())
                jwk = meta['public_key_jwk']
                self.assertEqual(set(jwk), {'kty', 'alg', 'pub'})
                self.assertEqual((jwk['kty'], jwk['alg']), ('AKP', 'ML-DSA-'+size))
                self.assertEqual(len(base64.urlsafe_b64decode(jwk['pub']+'='*((-len(jwk['pub']))%4))), length)
                self.assertEqual(meta['security_category'], category)
                usage = leaf.extensions.get_extension_for_class(x509.KeyUsage).value
                self.assertTrue(usage.digital_signature)
                self.assertFalse(usage.key_encipherment); self.assertFalse(usage.key_agreement)
                self.assertEqual((out/'cert.p12').stat().st_mode&0o777, 0o600)
                self.assertEqual((out/'ca.p12').stat().st_mode&0o777, 0o600)
                self.assertFalse((out/'key.pem').exists())
                with self.assertRaises(ValueError):load_bundle((out/'cert.p12').read_bytes(), b'wrong-password')
                # The existing Python S/MIME builder is a measured compatibility
                # boundary; OpenSSL CMS supplies the tested ML-DSA path.
                with self.assertRaisesRegex(TypeError, 'Only RSA & EC'):
                    pkcs7.PKCS7SignatureBuilder().set_data(b'test').add_signer(leaf, key, hashes.SHA512())
                protected = out/'test-key.encrypted.pem'
                protected.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.BestAvailableEncryption(self.password)))
                protected.chmod(0o600)
                data = b'Content-Type: text/plain\r\n\r\nDisposable ML-DSA S/MIME test.\r\n'
                signed = subprocess.run([openssl(), 'cms', '-sign', '-md', 'sha512', '-signer', str(out/'cert.pem'), '-inkey', str(protected),
                                         '-passin', 'env:YOUID_P12_PASSWORD', '-certfile', str(out/'ca.pem'), '-outform', 'SMIME'],
                                        input=data, capture_output=True, env=self.env, timeout=20, check=True).stdout
                checked = subprocess.run([openssl(), 'cms', '-verify', '-CAfile', str(out/'ca.pem')], input=signed, capture_output=True, timeout=20, check=True)
                self.assertEqual(checked.stdout, data)
                tampered = signed.replace(b'Disposable ML-DSA', b'Tampered!! ML-DSA', 1)
                self.assertNotEqual(tampered, signed)
                bad = subprocess.run([openssl(), 'cms', '-verify', '-CAfile', str(out/'ca.pem')], input=tampered, capture_output=True, timeout=20)
                self.assertNotEqual(bad.returncode, 0)
                if os.environ.get('YOUID_LEGACY_OPENSSL'):
                    old = subprocess.run([os.environ['YOUID_LEGACY_OPENSSL'], 'smime', '-verify', '-CAfile', str(out/'ca.pem')], input=signed, capture_output=True, timeout=20)
                    self.assertNotEqual(old.returncode, 0, 'Update the documented legacy compatibility result')
                # Changed AKP parameters must never pass the public binding gate.
                path = out/'profile.jsonld';original_profile=path.read_text();profile = json.loads(original_profile)
                node = next(n for n in profile['@graph'] if 'sec:publicKeyJwk' in n)
                node['sec:publicKeyJwk']['@value']['alg'] = 'ML-DSA-87' if size != '87' else 'ML-DSA-44'
                path.write_text(json.dumps(profile))
                with self.assertRaisesRegex(AssertionError, 'JWK differs'):validate_profiles(out)
                profile=json.loads(original_profile)
                node=next(n for n in profile['@graph'] if 'oplcert:SAN' in n)
                node['oplcert:SAN']={'@id':'https://example.invalid/wrong-san'}
                path.write_text(json.dumps(profile))
                with self.assertRaisesRegex(AssertionError,'SAN metadata'):validate_profiles(out)
                with self.assertRaisesRegex(SystemExit,'ML-DSA HTTP Message Signatures'):
                    load_p12(str(out/'cert.p12'),self.password)

    def test_tls13_and_tls12_boundaries(self):
        for size in ['44','65','87']:
            with self.subTest(parameter_set=size):
                out = self.generate('ml-dsa-'+size)
                key, cert, _ = load_bundle((out/'cert.p12').read_bytes(), self.password)
                private = out/'test-client.encrypted.pem'
                private.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.BestAvailableEncryption(self.password)));private.chmod(0o600)
                server_key = ec.generate_private_key(ec.SECP256R1())
                name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'localhost')]);now=datetime.now(timezone.utc)
                server_cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(server_key.public_key()).serial_number(x509.random_serial_number())
                               .not_valid_before(now-timedelta(minutes=1)).not_valid_after(now+timedelta(days=1))
                               .add_extension(x509.SubjectAlternativeName([x509.DNSName('localhost')]),False)
                               .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]),False).sign(server_key,hashes.SHA256()))
                pem, priv = out/'test-server.crt',out/'test-server.encrypted.pem'
                pem.write_bytes(server_cert.public_bytes(serialization.Encoding.PEM));priv.write_bytes(server_key.private_bytes(serialization.Encoding.PEM,serialization.PrivateFormat.PKCS8,serialization.BestAvailableEncryption(self.password)));priv.chmod(0o600)
                expected = describe(cert.public_key())['public_key_jwk']
                class Handler(BaseHTTPRequestHandler):
                    def log_message(self,*args):pass
                    def do_GET(self):
                        peer=x509.load_der_x509_certificate(self.connection.getpeercert(binary_form=True))
                        matched=describe(peer.public_key())['public_key_jwk']==expected
                        self.send_response(200 if matched else 403);self.end_headers();self.wfile.write(b'key bound' if matched else b'mismatch')
                server=HTTPServer(('127.0.0.1',0),Handler)
                context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(pem,priv,self.password)
                context.load_verify_locations(out/'ca.pem');context.verify_mode=ssl.CERT_REQUIRED
                server.socket=context.wrap_socket(server.socket,server_side=True)
                thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
                try:
                    client=ssl.create_default_context(cafile=str(pem));client.load_cert_chain(out/'cert.pem',private,self.password)
                    client.minimum_version=client.maximum_version=ssl.TLSVersion.TLSv1_3
                    with urlopen(f'https://localhost:{server.server_port}/',context=client,timeout=10) as response:self.assertEqual(response.read(),b'key bound')
                    client.minimum_version=client.maximum_version=ssl.TLSVersion.TLSv1_2
                    with self.assertRaises((URLError, ssl.SSLError)):urlopen(f'https://localhost:{server.server_port}/',context=client,timeout=5)
                finally:server.shutdown();server.server_close();thread.join()

    def test_existing_issuers_direct_signing_and_metadata_tampering(self):
        issuer = self.generate('ml-dsa-65')
        ca_password = self.root/'issuer-password';ca_password.write_bytes(self.password);ca_password.chmod(0o600)
        leaf = self.generate('ml-dsa-44', extra=('-M','local-ca','-A',str(issuer/'ca.p12'),'-F',str(ca_password)))
        _, cert, chain = load_bundle((leaf/'cert.p12').read_bytes(), self.password)
        self.assertEqual(describe(cert.public_key())['key_type'],'ml-dsa-44')
        self.assertEqual(describe(chain[0].public_key())['key_type'],'ml-dsa-65')
        self.assertEqual(cert.signature_algorithm_oid.dotted_string,'2.16.840.1.101.3.4.3.18')
        self.assertFalse((leaf/'ca.p12').exists())
        rsa = self.generate('rsa')
        mixed = self.generate('ml-dsa-87', extra=('-M','local-ca','-A',str(rsa/'ca.p12'),'-F',str(ca_password)))
        _, cert, chain = load_bundle((mixed/'cert.p12').read_bytes(), self.password)
        self.assertEqual(describe(chain[0].public_key())['key_type'],'rsa')
        self.assertEqual(cert.signature_hash_algorithm.name,'sha512')
        metadata = mixed/'cert_data.json';data=json.loads(metadata.read_text());data['public_key_jwk']['pub']='invalid-public-key';metadata.write_text(json.dumps(data))
        with self.assertRaisesRegex(AssertionError,'metadata mismatch'):validate_credentials(mixed,self.password)
        direct = self.generate('ml-dsa-44', style='premium', extra=('-M','direct-self-signed'))
        _, cert, chain = load_bundle((direct/'cert.p12').read_bytes(),self.password)
        self.assertFalse(chain);cert.verify_directly_issued_by(cert)
        self.assertFalse((direct/'ca.p12').exists())

    def test_selected_unsupported_provider_fails_before_keys(self):
        out = self.root/'bad-provider'
        run = subprocess.run(['bash',str(SCRIPT.with_name('generate_certificate.sh')),'--key-type','ml-dsa-44','--openssl','/nonexistent/youid-openssl',
                              '--common-name','Disposable','--webid','https://example.invalid/#me','--validity-days','7','--output-dir',str(out)],env=self.env,capture_output=True,timeout=20)
        self.assertNotEqual(run.returncode,0)
        self.assertFalse((out/'cert.p12').exists());self.assertFalse((out/'cert.pem').exists())


if __name__ == '__main__':unittest.main()
