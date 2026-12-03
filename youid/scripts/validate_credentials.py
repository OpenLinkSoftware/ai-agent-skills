#!/usr/bin/env python3
"""Validate a generated YouID credential bundle without changing it."""
import argparse
from datetime import datetime, timezone
import getpass
import json
import os
from pathlib import Path
import subprocess
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.serialization import pkcs12
from public_key import describe
from cryptography.x509.oid import ExtendedKeyUsageOID


def validate(folder, password):
    out = Path(folder)
    meta = json.loads((out/'cert_data.json').read_text())
    cert = x509.load_pem_x509_certificate((out/'cert.pem').read_bytes())
    key, bundled, chain = pkcs12.load_key_and_certificates((out/'cert.p12').read_bytes(), password)
    assert key is not None and bundled is not None, 'Personal bundle is missing its private key or certificate'
    assert cert.fingerprint(hashes.SHA256()) == bundled.fingerprint(hashes.SHA256()), 'Personal bundle contains the wrong certificate'
    def public(k):
        return k.public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    assert public(key.public_key()) == public(cert.public_key()), 'Personal private key mismatch'
    now = datetime.now(timezone.utc)
    assert cert.not_valid_before_utc <= now < cert.not_valid_after_utc, 'Personal certificate is outside its validity period'
    assert not cert.extensions.get_extension_for_class(x509.BasicConstraints).value.ca, 'Personal certificate must not be a CA'
    assert cert.extensions.get_extension_for_class(x509.KeyUsage).value.digital_signature, 'digitalSignature is required'
    eku = cert.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
    assert ExtendedKeyUsageOID.CLIENT_AUTH in eku, 'clientAuth is required'
    san = cert.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    assert meta['webid'] in san.get_values_for_type(x509.UniformResourceIdentifier), 'WebID SAN mismatch'
    assert meta.get('signature_algorithm') == cert.signature_algorithm_oid._name, 'Certificate signature algorithm metadata mismatch'
    actual = describe(cert.public_key())
    for field, value in actual.items():
        assert meta.get(field) == value, 'Public key metadata mismatch: '+field
    if actual['key_type'].startswith('ecdsa-'):
        ku = cert.extensions.get_extension_for_class(x509.KeyUsage).value
        assert not ku.key_encipherment and not ku.key_agreement, 'ECDSA signing key has inappropriate encryption usage'
    email = meta.get('subj_email', '')
    if email:
        assert email in san.get_values_for_type(x509.RFC822Name), 'Email SAN mismatch'
        assert ExtendedKeyUsageOID.EMAIL_PROTECTION in eku, 'emailProtection is required'
    if (out/'ca.pem').exists():
        issuers = x509.load_pem_x509_certificates((out/'ca.pem').read_bytes())
        assert issuers, 'Empty CA chain'
        ca = issuers[0]
        assert ca.extensions.get_extension_for_class(x509.BasicConstraints).value.ca, 'Issuer is not a CA'
        cert.verify_directly_issued_by(ca)
        assert cert.not_valid_after_utc <= ca.not_valid_after_utc, 'Personal lifetime exceeds its issuer'
        assert chain and chain[0].fingerprint(hashes.SHA256()) == ca.fingerprint(hashes.SHA256()), 'Personal bundle does not include its issuer'
        assert (out/'cert-chain.pem').read_bytes() == (out/'cert.pem').read_bytes()+(out/'ca.pem').read_bytes(), 'Combined chain does not match the public certificates'
        for purpose in ((['smimesign', 'smimeencrypt', 'sslclient'] if meta['key_type'] == 'rsa' else ['smimesign', 'sslclient']) if email else ['sslclient']):
            subprocess.run(['openssl', 'verify', '-purpose', purpose, '-CAfile', str(out/'ca.pem'), str(out/'cert.pem')], capture_output=True, check=True)
    else:
        assert not chain, 'Direct self-signing unexpectedly includes an issuer chain'
        cert.verify_directly_issued_by(cert)
    if meta['cert_type'] == 'self-signed' and email:
        assert (out/'ca.p12').exists(), 'App-compatible email generation requires a companion CA bundle'
        ca_key, ca_cert, _ = pkcs12.load_key_and_certificates((out/'ca.p12').read_bytes(), password)
        assert ca_key is not None and ca_cert is not None, 'CA private bundle is incomplete'
        assert ca_cert.fingerprint(hashes.SHA256()) == ca.fingerprint(hashes.SHA256()), 'CA bundle certificate mismatch'
        assert public(ca_key.public_key()) == public(ca.public_key()), 'CA private key mismatch'
        assert public(ca_key.public_key()) != public(key.public_key()), 'CA and personal credentials must have distinct keys'
        ca.verify_directly_issued_by(ca)
    return 'PASS: certificate identity, usage, validity, key pairing, issuer chain and companion CA credentials'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder')
    parser.add_argument('--password-file')
    args = parser.parse_args()
    password = (Path(args.password_file).read_bytes().rstrip(b'\r\n') if args.password_file
                else os.environ.get('YOUID_P12_PASSWORD', '').encode())
    if not password:
        password = getpass.getpass('PKCS#12 password: ').encode()
    try:
        print(validate(args.folder, password))
    except Exception as exc:
        parser.exit(1, 'Credential validation FAILED: '+(str(exc) if isinstance(exc, (AssertionError, ValueError)) else type(exc).__name__)+'\n')
