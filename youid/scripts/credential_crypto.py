"""Protected bundle interoperability helpers; never write plaintext private keys.

cryptography 50 supports ML-DSA keys/X.509 but its PKCS#12 API excludes these
keys. A selected OpenSSL 3.6+ executable handles their protected bundles.
Passwords go through a child environment, never process arguments or logs.
"""
import os
import re
import subprocess

from cryptography import x509
from cryptography.exceptions import UnsupportedAlgorithm
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.serialization import pkcs12


def openssl():
    return os.environ.get('YOUID_OPENSSL', 'openssl')


def require_mldsa(kind='ml-dsa-44'):
    try:
        version = subprocess.run([openssl(), 'version'], capture_output=True, timeout=15)
        match = re.search(rb'OpenSSL (\d+)\.(\d+)', version.stdout)
        if not match or tuple(map(int, match.groups())) < (3, 6):
            raise ValueError('ML-DSA bundle round trips require OpenSSL 3.6+')
        result = subprocess.run([openssl(), 'list', '-signature-algorithms'], capture_output=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise ValueError('ML-DSA requires a working OpenSSL 3.6+ selected with --openssl or YOUID_OPENSSL') from exc
    if result.returncode or kind.upper().encode() not in result.stdout.upper():
        raise ValueError('Selected OpenSSL does not provide '+kind+'; select OpenSSL 3.6+ with ML-DSA enabled')


def is_mldsa(key):
    return type(key).__name__.startswith('MLDSA')


def export_bundle(name, key, cert, chain, password):
    if not is_mldsa(key):
        return pkcs12.serialize_key_and_certificates(name, key, cert, chain or None, serialization.BestAvailableEncryption(password))
    require_mldsa()
    # OpenSSL accepts concatenated PEM key/certificates on stdin. The plaintext
    # private key lives only in process memory and the pipe, never a temp file.
    payload = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    payload += b''.join(c.public_bytes(serialization.Encoding.PEM) for c in [cert]+list(chain or []))
    env = {**os.environ, 'YOUID_BUNDLE_PASSWORD': password.decode()}
    result = subprocess.run([openssl(), 'pkcs12', '-export', '-provparam', 'ml-dsa.output_formats=seed-only', '-name', name.decode(), '-passout', 'env:YOUID_BUNDLE_PASSWORD'], input=payload, capture_output=True, env=env, timeout=30)
    if result.returncode:
        raise ValueError('Selected OpenSSL could not export the protected ML-DSA bundle')
    return result.stdout


def load_bundle(data, password):
    try:
        return pkcs12.load_key_and_certificates(data, password or None)
    except (ValueError, UnsupportedAlgorithm):
        # Includes ML-DSA bundles unsupported by the Python PKCS#12 API. A wrong
        # password still fails; there are no alternate passwords or credentials.
        require_mldsa()
    env = {**os.environ, 'YOUID_BUNDLE_PASSWORD': (password or b'').decode()}
    result = subprocess.run([openssl(), 'pkcs12', '-nodes', '-provparam', 'ml-dsa.output_formats=seed-only', '-passin', 'env:YOUID_BUNDLE_PASSWORD'], input=data, capture_output=True, env=env, timeout=30)
    if result.returncode:
        raise ValueError('Protected bundle password or format is invalid')
    match = re.search(br'-----BEGIN (?:RSA |EC )?PRIVATE KEY-----.*?-----END (?:RSA |EC )?PRIVATE KEY-----', result.stdout, re.S)
    if not match:
        raise ValueError('Protected bundle has no private key')
    key = serialization.load_pem_private_key(match[0], None)
    certs = [x509.load_pem_x509_certificate(c) for c in re.findall(br'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----', result.stdout, re.S)]
    public = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    leaf = next((c for c in certs if c.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo) == public), None)
    if leaf is None:
        raise ValueError('Bundle private key has no matching certificate')
    return key, leaf, [c for c in certs if c != leaf]
