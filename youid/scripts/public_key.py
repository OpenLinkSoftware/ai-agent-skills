"""Public-only key metadata and representation fragments shared by YouID tools.

EC keys use the published JSON Web Key 2020 vocabulary, not invented cert terms.
This representation does not imply that an RSA-only WebID-TLS service accepts EC.
"""
import base64
import html
import json

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa

try:
    from cryptography.hazmat.primitives.asymmetric import mldsa
except ImportError:
    mldsa = None

KEY_TYPES = ('rsa', 'ecdsa-p256', 'ecdsa-p384', 'ed25519', 'ml-dsa-44', 'ml-dsa-65', 'ml-dsa-87')


def new_key(kind):
    if kind.startswith('ml-dsa-') and kind in KEY_TYPES:
        if mldsa is None:
            raise ValueError('ML-DSA requires cryptography 50 or later')
        return getattr(mldsa, 'MLDSA'+kind.rsplit('-',1)[1]+'PrivateKey').generate()
    if kind == 'rsa':
        return rsa.generate_private_key(public_exponent=65537, key_size=2048)
    if kind in ('ecdsa-p256', 'ecdsa-p384'):
        return ec.generate_private_key(ec.SECP256R1() if kind.endswith('256') else ec.SECP384R1())
    if kind == 'ed25519':
        return ed25519.Ed25519PrivateKey.generate()
    raise ValueError('Unsupported key type: choose '+', '.join(KEY_TYPES))


def describe(key):
    def b64(raw):
        return base64.urlsafe_b64encode(raw).rstrip(b'=').decode()
    if isinstance(key, rsa.RSAPublicKey):
        n = key.public_numbers()
        jwk = {'kty': 'RSA', 'n': b64(n.n.to_bytes((n.n.bit_length()+7)//8, 'big')),
               'e': b64(n.e.to_bytes((n.e.bit_length()+7)//8, 'big'))}
        kind, label = 'rsa', f'RSA {key.key_size}'
        extra = {'modulus': format(n.n, 'X'), 'exponent': str(n.e)}
    elif isinstance(key, ec.EllipticCurvePublicKey):
        curves = {'secp256r1': ('P-256', 'ecdsa-p256'), 'secp384r1': ('P-384', 'ecdsa-p384')}
        if key.curve.name not in curves:
            raise ValueError('Unsupported EC curve')
        curve, kind = curves[key.curve.name]
        n, width = key.public_numbers(), (key.key_size+7)//8
        jwk = {'kty': 'EC', 'crv': curve, 'x': b64(n.x.to_bytes(width, 'big')), 'y': b64(n.y.to_bytes(width, 'big'))}
        label, extra = 'ECDSA '+curve, {'curve': curve, 'modulus': '', 'exponent': ''}
    elif isinstance(key, ed25519.Ed25519PublicKey):
        jwk = {'kty': 'OKP', 'crv': 'Ed25519', 'x': b64(key.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw))}
        kind, label, extra = 'ed25519', 'Ed25519', {'modulus': '', 'exponent': ''}
    elif mldsa is not None and isinstance(key, (mldsa.MLDSA44PublicKey, mldsa.MLDSA65PublicKey, mldsa.MLDSA87PublicKey)):
        size = type(key).__name__[5:7]
        label, kind = 'ML-DSA-'+size, 'ml-dsa-'+size
        jwk = {'kty': 'AKP', 'alg': label, 'pub': b64(key.public_bytes_raw())}
        extra = {'modulus': '', 'exponent': '', 'parameter_set': label, 'security_category': {'44': 2, '65': 3, '87': 5}[size]}
    else:
        raise ValueError('Unsupported public key')
    return dict(key_type=kind, key_label=label, public_key_jwk=jwk,
                public_key_pem=key.public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo).decode(),
                **extra)


def template_fields(metadata):
    jwk = json.dumps(metadata['public_key_jwk'], sort_keys=True, separators=(',', ':'))
    pem = metadata['public_key_pem']
    rsa_key = metadata['key_type'] == 'rsa'
    fields = [('sec:publicKeyJwk', jwk, 'rdf:JSON'), ('sec:publicKeyPem', pem, 'xsd:string')]
    if rsa_key:
        fields += [('cert:modulus', metadata['modulus'], 'xsd:hexBinary'), ('cert:exponent', metadata['exponent'], 'xsd:int')]
    # Literal escapes differ between RDF, JSON and HTML. Keep those boundaries explicit.
    ttl = '\n'.join(f'         {p} {json.dumps(v)}^^{t} ;' for p, v, t in fields)
    jld = ',\n'.join(f'      {json.dumps(p)}: '+json.dumps({'@value': json.loads(v) if t == 'rdf:JSON' else v, '@type': '@json' if t == 'rdf:JSON' else t}) for p, v, t in fields)+','
    rdfa = '\n'.join(f'<div property="{p}" datatype="{t}" content="{html.escape(v, quote=True)}"></div>' for p, v, t in fields)
    namespaces = {'sec': 'https://w3id.org/security#', 'cert': 'http://www.w3.org/ns/auth/cert#'}
    micro = '\n'.join(f'<meta itemprop="{namespaces[p.split(":")[0]]+p.split(":")[1]}" content="{html.escape(v, quote=True)}" />' for p, v, _ in fields)
    rows = ''.join('<div class="detail-item span-2"><span class="detail-label">'+html.escape(label)+'</span><span class="detail-value mono" style="overflow-wrap:anywhere;white-space:pre-wrap">'+html.escape(value)+'</span></div>' for label, value in [('Algorithm', metadata['key_label']), ('Public JWK', jwk), ('Public key (SPKI PEM)', pem)])
    key_type = 'cert:RSAPublicKey' if rsa_key else ('sec:JsonWebKey' if metadata['key_type'].startswith('ml-dsa-') else 'sec:JsonWebKey2020')
    return dict(public_key_type=key_type, public_key_type_iri=namespaces[key_type.split(':')[0]]+key_type.split(':')[1],
                key_properties_ttl=ttl, key_properties_jsonld=jld, key_properties_rdfa=rdfa,
                key_properties_microdata=micro, key_display_html=rows+rdfa)
