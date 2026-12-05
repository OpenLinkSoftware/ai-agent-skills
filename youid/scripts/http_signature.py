#!/usr/bin/env python3
"""YouID RFC 9421 HTTP Message Signatures helper.

Signs HTTP requests with the key in a YouID .p12, verifies them by resolving the
keyid through a WebID profile, and builds a Web Bot Auth key directory (the
shape Cloudflare verifies).

Subcommands
  sign       sign a request (profiles: webid | web-bot-auth)
  verify     verify a signed request; keyid is dereferenced from a WebID profile
  directory  emit the JWKS + signed response headers for
             /.well-known/http-message-signatures-directory

The .p12 passphrase is read from --keychain SERVICE (macOS Keychain),
$P12_PASSWORD, --password-file, or a prompt; never from argv, never printed.

Profiles
  webid         keyid = the key IRI in the WebID profile (e.g. <pubkey>#PublicKey).
                Algorithm follows the key: rsa-pss-sha512 | ecdsa-p256-sha256 | ed25519.
                Verifier: any server that dereferences the WebID (see `verify`).
  web-bot-auth  Cloudflare. Ed25519 only; keyid = RFC 7638 JWK thumbprint;
                tag="web-bot-auth"; covers @authority + signature-agent;
                adds Signature-Agent. Requires the operator to register the
                key directory with Cloudflare.
"""
import argparse
import base64
import getpass
import hashlib
import json
import os
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.exceptions import UnsupportedAlgorithm
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa, utils
from cryptography.hazmat.primitives.serialization import pkcs12


def b64(b):
    return base64.b64encode(b).decode()


def b64u(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


# ---------------------------------------------------------------- key material
def read_password(args):
    if args.keychain:
        r = subprocess.run(["security", "find-generic-password", "-s", args.keychain,
                            "-a", os.environ.get("USER", ""), "-w"], capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.rstrip("\n").encode()
        sys.exit("error: Keychain item '%s' is empty or unreadable; supply the passphrase another way" % args.keychain)
    if args.password_file:
        return open(args.password_file, "rb").read().rstrip(b"\r\n")
    if os.environ.get("P12_PASSWORD") is not None:
        return os.environ["P12_PASSWORD"].encode()
    return getpass.getpass(".p12 passphrase: ").encode()


def load_p12(path, password):
    try:
        with open(path, "rb") as bundle:
            key, cert, _ = pkcs12.load_key_and_certificates(bundle.read(), password)
    except (ValueError, UnsupportedAlgorithm):
        sys.exit("error: invalid bundle password or unsupported private-key format. "
                 "ML-DSA HTTP Message Signatures are not implemented by this helper; "
                 "do not silently substitute another credential.")
    if key is None:
        sys.exit("error: no private key in " + path)
    return key, cert


def jwk_of(public_key):
    if isinstance(public_key, ed25519.Ed25519PublicKey):
        raw = public_key.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        return {"kty": "OKP", "crv": "Ed25519", "x": b64u(raw)}
    if isinstance(public_key, ec.EllipticCurvePublicKey):
        n = public_key.public_numbers()
        size = (public_key.curve.key_size + 7) // 8
        return {"kty": "EC", "crv": "P-256", "x": b64u(n.x.to_bytes(size, "big")),
                "y": b64u(n.y.to_bytes(size, "big"))}
    n = public_key.public_numbers()
    return {"kty": "RSA", "n": b64u(n.n.to_bytes((n.n.bit_length() + 7) // 8, "big")),
            "e": b64u(n.e.to_bytes((n.e.bit_length() + 7) // 8, "big"))}


def jwk_thumbprint(jwk):
    """RFC 7638: SHA-256 over the required members, lexicographic, no whitespace."""
    required = {"OKP": ["crv", "kty", "x"], "EC": ["crv", "kty", "x", "y"], "RSA": ["e", "kty", "n"]}[jwk["kty"]]
    canon = json.dumps({k: jwk[k] for k in required}, separators=(",", ":"), sort_keys=True)
    return b64u(hashlib.sha256(canon.encode()).digest())


def alg_for(key):
    if isinstance(key, rsa.RSAPrivateKey):
        return "rsa-pss-sha512"
    if isinstance(key, ed25519.Ed25519PrivateKey):
        return "ed25519"
    if isinstance(key, ec.EllipticCurvePrivateKey) and key.curve.name == "secp256r1":
        return "ecdsa-p256-sha256"
    sys.exit("error: unsupported key type for RFC 9421")


def sign_bytes(key, alg, data):
    if alg == "rsa-pss-sha512":
        return key.sign(data, padding.PSS(mgf=padding.MGF1(hashes.SHA512()), salt_length=64), hashes.SHA512())
    if alg == "rsa-v1_5-sha256":
        return key.sign(data, padding.PKCS1v15(), hashes.SHA256())
    if alg == "ed25519":
        return key.sign(data)
    if alg == "ecdsa-p256-sha256":
        r, s = utils.decode_dss_signature(key.sign(data, ec.ECDSA(hashes.SHA256())))
        return r.to_bytes(32, "big") + s.to_bytes(32, "big")  # RFC 9421 §3.3.4: raw r||s
    sys.exit("error: unsupported alg " + alg)


def verify_bytes(pub, alg, data, sig):
    if alg == "rsa-pss-sha512":
        pub.verify(sig, data, padding.PSS(mgf=padding.MGF1(hashes.SHA512()), salt_length=64), hashes.SHA512())
    elif alg == "rsa-v1_5-sha256":
        pub.verify(sig, data, padding.PKCS1v15(), hashes.SHA256())
    elif alg == "ed25519":
        pub.verify(sig, data)
    elif alg == "ecdsa-p256-sha256":
        pub.verify(utils.encode_dss_signature(int.from_bytes(sig[:32], "big"), int.from_bytes(sig[32:], "big")),
                   data, ec.ECDSA(hashes.SHA256()))
    else:
        raise ValueError("unsupported alg " + alg)


# --------------------------------------------------------------- signature base
def derived(component, method, url):
    u = urllib.parse.urlsplit(url)
    if component == "@method":
        return method.upper()
    if component == "@target-uri":
        return url
    if component == "@authority":
        return u.netloc.lower()
    if component == "@scheme":
        return u.scheme.lower()
    if component == "@path":
        return u.path or "/"
    if component == "@query":
        return "?" + u.query
    sys.exit("error: unsupported derived component " + component)


def format_params(components, params):
    out = "(" + " ".join('"%s"' % c for c in components) + ")"
    for k, v in params:
        out += ";%s=%s" % (k, v if isinstance(v, int) else '"%s"' % v)
    return out


def signature_base(components, params, method, url, headers):
    lines = []
    for c in components:
        val = derived(c, method, url) if c.startswith("@") else " ".join(headers[c.lower()].split())
        lines.append('"%s": %s' % (c, val))
    lines.append('"@signature-params": ' + format_params(components, params))
    return "\n".join(lines)


def parse_headers(items):
    out = {}
    for h in items or []:
        k, v = h.split(":", 1)
        out[k.strip().lower()] = v.strip()
    return out


# ------------------------------------------------------------------------ sign
def cmd_sign(a):
    key, _ = load_p12(a.p12, read_password(a))
    method, url = a.method.upper(), a.url
    headers = parse_headers(a.header)
    body = None
    if a.body_file:
        body = open(a.body_file, "rb").read()
    elif a.data is not None:
        body = a.data.encode()

    now = int(time.time())
    out_headers = {}

    if a.profile == "web-bot-auth":
        if not isinstance(key, ed25519.Ed25519PrivateKey):
            sys.exit("error: Cloudflare (Web Bot Auth) accepts Ed25519 only; this .p12 holds %s. "
                     "Generate one with: generate_certificate.sh --key-type ed25519 ..." % type(key).__name__)
        if not a.signature_agent:
            sys.exit("error: --signature-agent https://<directory-host> is required for web-bot-auth")
        alg = "ed25519"
        keyid = jwk_thumbprint(jwk_of(key.public_key()))
        sa = '"%s"' % a.signature_agent  # Cloudflare rejects the dictionary form
        headers["signature-agent"] = sa
        out_headers["Signature-Agent"] = sa
        components = ["@authority", "signature-agent"]
        params = [("created", now), ("keyid", keyid), ("alg", alg), ("expires", now + a.ttl),
                  ("nonce", b64(secrets.token_bytes(48))), ("tag", "web-bot-auth")]
    else:
        alg = a.alg or alg_for(key)
        if not a.keyid:
            sys.exit("error: --keyid <WebID key IRI> is required for the webid profile "
                     "(the <pubkey_url>#PublicKey node in profile.ttl)")
        components = ["@method", "@authority", "@path"]
        if body is not None:
            digest = "sha-256=:%s:" % b64(hashlib.sha256(body).digest())
            headers["content-digest"] = digest
            out_headers["Content-Digest"] = digest
            components.append("content-digest")
        params = [("created", now), ("expires", now + a.ttl), ("keyid", a.keyid), ("alg", alg),
                  ("nonce", b64(secrets.token_bytes(24))), ("tag", a.tag)]

    base = signature_base(components, params, method, url, headers)
    sig = sign_bytes(key, alg, base.encode())
    out_headers["Signature-Input"] = "%s=%s" % (a.label, format_params(components, params))
    out_headers["Signature"] = "%s=:%s:" % (a.label, b64(sig))

    if a.show_base:
        print("--- signature base ---\n" + base + "\n----------------------", file=sys.stderr)

    if a.send:
        req = urllib.request.Request(url, data=body, method=method)
        for k, v in {**{k: v for k, v in headers.items() if k not in ("content-digest", "signature-agent")},
                     **out_headers}.items():
            req.add_header(k, v)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                print("HTTP %d" % r.status)
                print(r.read(2000).decode(errors="replace"))
        except urllib.error.HTTPError as e:
            print("HTTP %d %s" % (e.code, e.reason))
            print(e.read(2000).decode(errors="replace"))
    elif a.format == "curl":
        hs = " ".join("-H '%s: %s'" % (k, v) for k, v in out_headers.items())
        print("curl -X %s %s '%s'" % (method, hs, url))
    else:
        print(json.dumps(out_headers, indent=2))


# ---------------------------------------------------------------------- verify
def parse_sig(headers, label):
    sig_input = headers["signature-input"]
    raw = None
    for member in sig_input.split(", "):
        if member.startswith(label + "="):
            raw = member[len(label) + 1:]
    if raw is None:
        sys.exit("error: no Signature-Input member " + label)
    lst, _, rest = raw.partition(")")
    components = [c.strip('"') for c in lst.lstrip("(").split()]
    params = []
    for p in rest.split(";")[1:]:
        k, _, v = p.partition("=")
        params.append((k, v.strip('"') if v.startswith('"') else int(v)))
    sig = None
    for member in headers["signature"].split(", "):
        if member.startswith(label + "="):
            sig = base64.b64decode(member[len(label) + 1:].strip(":"))
    if sig is None:
        sys.exit("error: no Signature member " + label)
    return components, params, sig


def public_key_from_webid(keyid, profile_path=None):
    """Dereference keyid (fragment stripped), find the key node, return an RSA public key."""
    import rdflib
    CERT = rdflib.Namespace("http://www.w3.org/ns/auth/cert#")
    g = rdflib.Graph()
    doc = keyid.split("#")[0]
    if profile_path:
        g.parse(profile_path)
    else:
        if urllib.parse.urlsplit(doc).scheme != "https":
            sys.exit("error: refusing non-https keyid dereference (SSRF guard)")
        g.parse(doc)
    node = rdflib.URIRef(keyid)
    mod, exp = g.value(node, CERT.modulus), g.value(node, CERT.exponent)
    if mod is None or exp is None:
        sys.exit("FAIL: %s has no cert:modulus/cert:exponent in the profile" % keyid)
    owners = list(g.subjects(CERT.key, node))
    return rsa.RSAPublicNumbers(int(str(exp)), int(str(mod), 16)).public_key(), owners


def cmd_verify(a):
    headers = parse_headers(a.header)
    components, params, sig = parse_sig(headers, a.label)
    p = dict(params)
    now = int(time.time())
    if "expires" in p and p["expires"] < now:
        sys.exit("FAIL: signature expired")
    if "created" in p and p["created"] > now + 60:
        sys.exit("FAIL: created is in the future")
    alg = p.get("alg", "rsa-pss-sha512")
    pub, owners = public_key_from_webid(p["keyid"], a.profile_file)
    if not owners:
        sys.exit("FAIL: no WebID in the profile claims this key via cert:key")
    base = signature_base(components, params, a.method, a.url, headers)
    try:
        verify_bytes(pub, alg, base.encode(), sig)
    except Exception as e:
        sys.exit("FAIL: signature does not verify (%s)" % type(e).__name__)
    print("OK: verified alg=%s keyid=%s" % (alg, p["keyid"]))
    for o in owners:
        print("    signed by WebID: %s" % o)


# ------------------------------------------------------------------- directory
def cmd_directory(a):
    key, _ = load_p12(a.p12, read_password(a))
    if not isinstance(key, ed25519.Ed25519PrivateKey):
        sys.exit("error: Web Bot Auth directories hold Ed25519 keys; this .p12 does not")
    jwk = jwk_of(key.public_key())
    tp = jwk_thumbprint(jwk)
    now = int(time.time())
    sigparams = '("@authority";req);created=%d;expires=%d;keyid="%s";alg="ed25519";tag="http-message-signatures-directory"' % (
        now, now + a.ttl, tp)
    base = '"@authority";req: %s\n"@signature-params": %s' % (a.authority.lower(), sigparams)
    sig = key.sign(base.encode())
    os.makedirs(a.out_dir, exist_ok=True)
    body_path = os.path.join(a.out_dir, "http-message-signatures-directory")
    open(body_path, "w").write(json.dumps({"keys": [jwk]}, indent=2) + "\n")
    hdr_path = body_path + ".headers.json"
    open(hdr_path, "w").write(json.dumps({
        "Content-Type": "application/http-message-signatures-directory+json",
        "Signature-Input": "sig1=" + sigparams,
        "Signature": "sig1=:%s:" % b64(sig),
    }, indent=2) + "\n")
    print("directory body  : " + body_path)
    print("response headers: " + hdr_path)
    print("JWK thumbprint (keyid): " + tp)
    print("Serve at https://%s/.well-known/http-message-signatures-directory with those headers." % a.authority)
    print("NOTE: the response Signature expires in %ds; regenerate and re-serve before then." % a.ttl)


# ------------------------------------------------------------------------ main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def pw(p):
        p.add_argument("--keychain", metavar="SERVICE", help="macOS Keychain service holding the .p12 passphrase")
        p.add_argument("--password-file")

    s = sub.add_parser("sign", help="sign a request with the .p12 key")
    pw(s)
    s.add_argument("--p12", required=True)
    s.add_argument("--profile", choices=["webid", "web-bot-auth"], default="webid")
    s.add_argument("--method", default="GET")
    s.add_argument("--url", required=True)
    s.add_argument("--keyid", help="webid profile: key IRI from the WebID profile")
    s.add_argument("--alg", help="webid profile override, e.g. rsa-v1_5-sha256")
    s.add_argument("--tag", default="webid-http-sig")
    s.add_argument("--signature-agent", help="web-bot-auth: https:// URL of the directory host")
    s.add_argument("--label", default="sig1")
    s.add_argument("--ttl", type=int, default=60, help="seconds until expires (default 60)")
    s.add_argument("-H", "--header", action="append", help="'Name: value'; repeatable")
    s.add_argument("--data")
    s.add_argument("--body-file")
    s.add_argument("--send", action="store_true", help="perform the request and print the response")
    s.add_argument("--format", choices=["json", "curl"], default="curl")
    s.add_argument("--show-base", action="store_true", help="print the signature base to stderr")
    s.set_defaults(fn=cmd_sign)

    v = sub.add_parser("verify", help="verify via WebID key dereference (RSA cert:key)")
    v.add_argument("--method", default="GET")
    v.add_argument("--url", required=True)
    v.add_argument("-H", "--header", action="append", required=True, help="include Signature-Input and Signature")
    v.add_argument("--label", default="sig1")
    v.add_argument("--profile-file", help="read the WebID profile locally instead of dereferencing keyid")
    v.set_defaults(fn=cmd_verify)

    d = sub.add_parser("directory", help="emit Web Bot Auth key directory + signed headers")
    pw(d)
    d.add_argument("--p12", required=True)
    d.add_argument("--authority", required=True, help="host serving the directory, e.g. example.org")
    d.add_argument("--out-dir", default="./webbotauth")
    d.add_argument("--ttl", type=int, default=86400)
    d.set_defaults(fn=cmd_directory)

    args = ap.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
