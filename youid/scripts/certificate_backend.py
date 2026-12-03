#!/usr/bin/env python3
"""YouID personal-CA, local-CA and directly self-signed certificate generation.

Passwords are read from the environment or a file, never logged. This backend
does not install certificates, change trust stores, or publish private bundles.
"""
import argparse
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import urllib.parse
import urllib.request

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
from public_key import new_key


def password_file(path, env):
    return Path(path).read_bytes().rstrip(b'\r\n') if path else os.environ.get(env, '').encode()


def generate(a):
    if not a.days:
        raise ValueError('Certificate duration must be explicitly supplied after elicitation')
    out = Path(a.output_dir)
    outputs = ['cert.pem', 'cert.crt', 'cert.p12', 'cert_data.json', 'ca.pem', 'ca.cer', 'ca.p12', 'cert-chain.pem', 'key.pem']
    if any((out/f).exists() for f in outputs):
        raise ValueError('Output already contains credentials; choose a fresh directory')
    if a.ca_url and a.ca_p12:
        raise ValueError('Select either --ca-url or --ca-p12')
    if a.mode == 'local-ca' and not (a.ca_url or a.ca_p12):
        raise ValueError('local-ca requires --ca-p12 or an explicitly supplied --ca-url')
    if a.mode != 'local-ca' and (a.ca_url or a.ca_p12 or a.ca_password_file):
        raise ValueError('CA inputs require --mode local-ca')
    password = os.environ.get('YOUID_P12_PASSWORD', '').encode()
    if not password:
        raise ValueError('A nonempty PKCS#12 password is required')
    now = datetime.now(timezone.utc).replace(microsecond=0)
    if str(a.days).startswith('months:'):
        import calendar
        months = int(str(a.days).split(':', 1)[1])
        if months < 1:
            raise ValueError('Duration must be positive')
        year, month = divmod(now.year*12+now.month-1+months, 12)
        end = now.replace(year=year, month=month+1, day=min(now.day, calendar.monthrange(year, month+1)[1]))
    else:
        days = int(a.days)
        if days < 1:
            raise ValueError('Duration must be positive')
        end = now + timedelta(days=days)
    attributes = [(NameOID.COMMON_NAME, a.common_name), (NameOID.EMAIL_ADDRESS, a.email),
                  (NameOID.ORGANIZATION_NAME, a.org), (NameOID.COUNTRY_NAME, a.country),
                  (NameOID.STATE_OR_PROVINCE_NAME, a.state)]
    subject = x509.Name([x509.NameAttribute(oid, value) for oid, value in attributes if value])
    key = new_key(a.key_type)
    def signing_hash(private):
        if isinstance(private, ed25519.Ed25519PrivateKey):
            return None
        if isinstance(private, ec.EllipticCurvePrivateKey):
            return hashes.SHA256() if private.key_size == 256 else hashes.SHA384()
        return hashes.SHA512()
    algorithm = signing_hash(key)
    san_names = [x509.UniformResourceIdentifier(a.webid)]
    if a.email:
        san_names.append(x509.RFC822Name(a.email))
    san = x509.SubjectAlternativeName(san_names)
    usages = [ExtendedKeyUsageOID.CLIENT_AUTH]
    if a.email:
        usages.append(ExtendedKeyUsageOID.EMAIL_PROTECTION)
    usage = x509.ExtendedKeyUsage(usages)
    ca_key, ca, chain = None, None, []
    new_ca = a.mode == 'self-signed' and bool(a.email)
    if new_ca:
        ca_key = new_key(a.key_type)
        ca_subject = x509.Name([x509.NameAttribute(oid, a.common_name+' CA' if oid == NameOID.COMMON_NAME else value) for oid, value in attributes if value])
        ca = (x509.CertificateBuilder().subject_name(ca_subject).issuer_name(ca_subject)
              .public_key(ca_key.public_key()).serial_number(x509.random_serial_number())
              .not_valid_before(now).not_valid_after(end)
              .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
              .add_extension(x509.KeyUsage(True, False, False, False, False, True, True, False, False), critical=True)
              .add_extension(usage, critical=False).add_extension(san, critical=False)
              .add_extension(x509.SubjectKeyIdentifier.from_public_key(ca_key.public_key()), critical=False)
              .sign(ca_key, signing_hash(ca_key)))
        chain = [ca]
    elif a.mode == 'local-ca' and a.ca_p12:
        ca_key, ca, extra = pkcs12.load_key_and_certificates(Path(a.ca_p12).read_bytes(), password_file(a.ca_password_file, 'YOUID_CA_PASSWORD') or None)
        if ca_key is None or ca is None:
            raise ValueError('CA bundle must contain a certificate and private key')
        if ca_key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo) != ca.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo):
            raise ValueError('CA certificate and private key do not match')
        if not ca.extensions.get_extension_for_class(x509.BasicConstraints).value.ca:
            raise ValueError('Supplied issuer is not a CA certificate')
        try:
            if not ca.extensions.get_extension_for_class(x509.KeyUsage).value.key_cert_sign:
                raise ValueError('CA does not permit certificate signing')
        except x509.ExtensionNotFound:
            pass
        if not ca.not_valid_before_utc <= now < ca.not_valid_after_utc:
            raise ValueError('Supplied CA certificate is not currently valid')
        end = min(end, ca.not_valid_after_utc)
        chain = [ca] + list(extra or [])
    builder = (x509.CertificateBuilder().subject_name(subject).issuer_name(ca.subject if ca else subject)
               .public_key(key.public_key()).serial_number(x509.random_serial_number())
               .not_valid_before(now).not_valid_after(end)
               .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
               .add_extension(x509.KeyUsage(True, False, bool(a.email) and a.key_type == 'rsa', False, False, False, False, False, False), critical=True)
               .add_extension(usage, critical=False).add_extension(san, critical=False)
               .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
               .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key((ca_key or key).public_key()), critical=False))
    builder = builder.add_extension(x509.UnrecognizedExtension(x509.ObjectIdentifier('2.16.840.1.113730.1.1'), b'\x03\x02\x05\xa0' if a.email else b'\x03\x02\x07\x80'), critical=False)
    if a.mode == 'local-ca' and a.ca_url:
        # Same CSR form and response contract as Certificate.uploadCSR in the app.
        import json
        request = x509.CertificateSigningRequestBuilder().subject_name(subject)
        request = (request.add_extension(san, critical=False)
                   .add_extension(usage, critical=False)
                   .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
                   .add_extension(x509.KeyUsage(True, False, bool(a.email) and a.key_type == 'rsa', False, False, False, False, False, False), critical=True))
        csr = request.sign(key, algorithm).public_bytes(serialization.Encoding.PEM).decode()
        scheme = urllib.parse.urlsplit(a.ca_url).scheme
        if scheme not in ['https', 'http']:
            raise ValueError('CA URL must use HTTP or HTTPS')
        data = urllib.parse.urlencode({'csr': csr, 'cip': 'sha256'}).encode()
        req = urllib.request.Request(a.ca_url, data=data, headers={'Content-Type': 'application/x-www-form-urlencoded'})
        with urllib.request.urlopen(req, timeout=30) as response:
            result = json.loads(response.read(2_000_001))
        if str(result.get('retcode')) != '0' or not result.get('data') or not result.get('ca_data'):
            raise ValueError('CA response did not contain a successful certificate and issuer chain')
        cert = x509.load_pem_x509_certificate(urllib.parse.unquote(result['data']).encode())
        chain = x509.load_pem_x509_certificates(urllib.parse.unquote(result['ca_data']).encode())
        if not chain:
            raise ValueError('CA returned an empty issuer chain')
        ca = chain[0]
        # Fail closed if the CA replaced the requested key, identity, or usage.
        if cert.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo) != key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo):
            raise ValueError('CA returned a certificate for a different public key')
        returned_san = cert.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
        if a.webid not in returned_san.get_values_for_type(x509.UniformResourceIdentifier):
            raise ValueError('CA returned a certificate without the requested WebID')
        if a.email and a.email not in returned_san.get_values_for_type(x509.RFC822Name):
            raise ValueError('CA returned a certificate without the requested email SAN')
        if cert.extensions.get_extension_for_class(x509.BasicConstraints).value.ca:
            raise ValueError('CA returned an issuing certificate instead of a personal certificate')
    else:
        signing_key = ca_key or key
        cert = builder.sign(signing_key, signing_hash(signing_key))
    # Validate the final certificate, key binding, and issuer chain before output.
    validation_now = datetime.now(timezone.utc)
    if not cert.not_valid_before_utc <= validation_now < cert.not_valid_after_utc:
        raise ValueError('Personal certificate is not currently valid')
    if not cert.extensions.get_extension_for_class(x509.KeyUsage).value.digital_signature:
        raise ValueError('Personal certificate does not permit digital signatures')
    final_ku = cert.extensions.get_extension_for_class(x509.KeyUsage).value
    if a.key_type.startswith('ecdsa-') and (final_ku.key_encipherment or final_ku.key_agreement):
        raise ValueError('ECDSA signing certificate must not claim encryption or key agreement')
    final_usage = cert.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
    if ExtendedKeyUsageOID.CLIENT_AUTH not in final_usage:
        raise ValueError('Personal certificate does not permit clientAuth')
    if a.email and ExtendedKeyUsageOID.EMAIL_PROTECTION not in final_usage:
        raise ValueError('Personal certificate does not permit emailProtection')
    cert.verify_directly_issued_by(ca or cert)
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.youid-', dir=out) as tmp:
        stage = Path(tmp)
        pem = cert.public_bytes(serialization.Encoding.PEM)
        (stage/'cert.pem').write_bytes(pem)
        (stage/'cert.crt').write_bytes(cert.public_bytes(serialization.Encoding.DER))
        if chain:
            ca_pem = b''.join(c.public_bytes(serialization.Encoding.PEM) for c in chain)
            (stage/'ca.pem').write_bytes(ca_pem)
            (stage/'ca.cer').write_bytes(ca_pem)
            (stage/'cert-chain.pem').write_bytes(pem+ca_pem)
            subprocess.run(['openssl', 'verify', '-purpose', 'smimesign' if a.email else 'sslclient', '-CAfile', str(stage/'ca.pem'), str(stage/'cert.pem')], check=True, capture_output=True)
        (stage/'cert.p12').write_bytes(pkcs12.serialize_key_and_certificates(a.common_name.encode(), key, cert, chain or None, serialization.BestAvailableEncryption(password)))
        if new_ca:
            (stage/'ca.p12').write_bytes(pkcs12.serialize_key_and_certificates((a.common_name+' CA').encode(), ca_key, ca, None, serialization.BestAvailableEncryption(password)))
        for f in stage.iterdir():
            f.chmod(0o600 if f.suffix == '.p12' else 0o644)
            shutil.move(str(f), out/f.name)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for flag, default in [('mode', 'self-signed'), ('common-name', ''), ('webid', ''), ('email', ''), ('org', ''), ('country', ''), ('state', ''), ('key-type', 'rsa'), ('output-dir', ''), ('ca-p12', ''), ('ca-password-file', ''), ('ca-url', '')]:
        parser.add_argument('--'+flag, default=default)
    parser.add_argument('--days', required=True)
    try:
        generate(parser.parse_args())
    except Exception as exc:
        # Never expose provider responses, key material, or passwords in errors.
        parser.exit(1, 'Certificate generation failed: '+(str(exc) if isinstance(exc, ValueError) else type(exc).__name__)+'\n')
