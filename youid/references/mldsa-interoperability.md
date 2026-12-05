# ML-DSA credentials and interoperability

ML-DSA support covers certificate/companion-CA generation, protected bundles,
public WebID key representations, and local validation. It is not a claim that
every mail client, TLS peer, or WebID-TLS deployment accepts these credentials.

The underlying signature algorithm is standardized in [NIST FIPS 204](https://csrc.nist.gov/pubs/fips/204/final).

## Preferences to elicit

Before generating user credentials, collect or reuse explicit choices for this
operation:

1. **Algorithm family:** classical RSA/ECDSA, or post-quantum ML-DSA. Do not
   silently migrate an existing identity or substitute a classical algorithm.
2. **ML-DSA parameter set:** ML-DSA-44 (NIST category 2), ML-DSA-65 (category 3),
   or ML-DSA-87 (category 5). Higher sets have larger public keys, signatures and
   certificates. These are parameter sets, not elliptic curves. There is no
   implicit ML-DSA parameter-set default.
3. **CA workflow:** a new companion CA uses a distinct key of the same selected
   parameter set. Alternatively, explicitly select an existing CA. An ML-DSA
   leaf issued by an RSA/ECDSA CA has a classical certificate signature; it is
   not a fully post-quantum signature chain. Composite/hybrid signatures are
   not implemented by this option.
4. **Duration and units:** elicit the lifetime for both new certificates; do not
   inherit an earlier generation's lifetime. Existing CA expiry caps issuance.
5. **Intended consumers and profile style:** explain measured compatibility
   limits before publication, client installation or migration. Confirm the
   selected OpenSSL executable when multiple versions are installed.

The shell CLI retains RSA as a backwards-compatible default. That is not an
elicited answer for agent workflows. Disposable automated fixtures use explicit
parameters and never replace user credentials.

## Requirements and commands

Use Python with `cryptography` 50+ for ML-DSA key/X.509 support, and an explicitly
selected OpenSSL 3.6+ with the relevant ML-DSA implementation enabled. Full profile
workflows additionally require `rdflib`, `beautifulsoup4`, and `pyRdfa3`.

```sh
# Password comes from approved secure storage into the environment, not argv.
export YOUID_OPENSSL=/path/to/openssl
bash scripts/generate_identity.sh -n 'Example Identity' \
  -w 'https://example.invalid/identity/index.html#netid' \
  -e 'identity@example.invalid' -K ml-dsa-65 -L SELECTED_MONTHS \
  -b 'https://example.invalid/identity/' -d /path/to/fresh-output
```

Replace `SELECTED_MONTHS` with the elicited positive integer; use `-V` for days.
The direct certificate CLI accepts `--key-type ml-dsa-44|ml-dsa-65|ml-dsa-87`
and `--openssl /path/to/openssl`. The identity CLI accepts `-O` for that path.
These selections apply consistently to generation, metadata and validation.
Unsupported providers fail; the workflow never silently falls back to RSA.
ACME continues to reject non-RSA selections. An explicit CSR service must
actually support the algorithm; local CSR handling does not establish remote
issuer compatibility.

Pure ML-DSA certificate/CSR signatures use the algorithm's intrinsic hashing;
pass `None`, not an external SHA digest, to the X.509 signing API. Signature
algorithm identifiers follow [RFC 9881](https://www.rfc-editor.org/rfc/rfc9881.html).
Signing-only leaf Key Usage excludes key encipherment/key agreement; email and
client-authentication EKUs remain explicit. The companion CA has its own key,
`CA:TRUE`, certificate-signing usage, and protected `ca.p12`.

## Bundles and public profiles

The Python PKCS#12 API does not accept ML-DSA private keys in the tested
`cryptography` 50.0.1 release. `credential_crypto.py` uses the selected OpenSSL
for those bundle operations, with passwords in a captured child environment.
Unencrypted private-key bytes are passed only through memory/pipes. No plaintext
private key file is created. Outputs retain mode `0600` for private bundles.

OpenSSL 3.6 can emit several ML-DSA PKCS#8 formats. The bridge explicitly selects
`ml-dsa.output_formats=seed-only`, permitting the Python ML-DSA API to read the
key again. This is why the bridge requires 3.6+, even though OpenSSL introduced
ML-DSA algorithms in 3.5. See the [OpenSSL ML-DSA key documentation](https://docs.openssl.org/3.6/man7/EVP_PKEY-ML-DSA/).
The backend does not change global OpenSSL configuration or trust stores.

Public profiles publish SPKI PEM and the public AKP JWK from
[RFC 9964](https://www.rfc-editor.org/rfc/rfc9964.html): `kty=AKP`,
`alg=ML-DSA-44|ML-DSA-65|ML-DSA-87`, and base64url `pub`. They never publish
`priv` or seed material. ML-DSA nodes use `sec:JsonWebKey` with
`sec:publicKeyJwk`/`rdf:JSON` from the [Security Vocabulary](https://www.w3.org/2025/credentials/vcdi/vocab/v2/vocabulary.html); they contain neither RSA modulus/exponent nor an
EC curve. Standalone/embedded Turtle, JSON-LD and RDFa are checked against the
actual certificate. Existing delegate identities remain separate.

## S/MIME tests and limits

RFC 9882 specifies [ML-DSA in CMS](https://www.rfc-editor.org/rfc/rfc9882.html).
With signed attributes, SHA-512 is used for the CMS content digest; this does
not turn the underlying pure ML-DSA signature into HashML-DSA.

On 2026-12-05, all three parameter sets passed OpenSSL 3.6.2 CMS signing and
trusted S/MIME verification against their companion CA. Altered signed content
was rejected. Apple LibreSSL 3.3.6 could not verify these messages. The existing
Python `PKCS7SignatureBuilder` rejected ML-DSA keys (RSA/EC-only in the tested
50.0.1 release). These are measured limits, not silent fallback conditions.

The test suite uses an encrypted PKCS#8 test file (mode `0600`) for OpenSSL CMS;
plaintext private keys are never written. No mail is sent by these tests.
Current smime-email Python signing instructions are not an ML-DSA integration;
Thunderbird/Mail/Outlook imports, native delivery and received-signature tests
remain separate authorized tasks. Do not claim them from successful CMS tests.

## TLS and WebID-TLS tests

Local OpenSSL 3.6.2 client authentication with a matching ML-DSA public key
passed over TLS 1.3 for all three parameter sets. The same tests did not complete
client authentication over TLS 1.2. Python's TLS library must itself support the
algorithm; selecting a newer CLI executable does not upgrade Python `ssl`, curl,
Thunderbird, or a remote server.

Local key-binding validation is distinct from live WebID-TLS acceptance. Record
HTTP status, transport errors, returned identity and certificate fingerprint;
a page load, certificate upload or HTTP 200 is not proof of WebID-TLS.

## Live ODS QA results (2026-12-05)

Disposable public profiles were hosted in a separate URIBurner test collection.
The ECDSA P-256 control returned the exact WebID/SAN and matching certificate
SHA-1 digest over TLS 1.2 and TLS 1.3 with Python 3.14.4/OpenSSL 3.6.2. Thus
host access and the verification service worked for the control credential.

All three ML-DSA parameter sets reached the ODS QA application over TLS 1.3, but verification returned
HTTP 500: **“The certificate's public key not supported”** from the certificate
public-key extraction operation. TLS 1.2 returned `error=noCertficate` (the
service's exact spelling), without identity verification. Do not describe
reaching HTTP 500, or the TLS 1.2 HTTP-200 error page, as a WebID-TLS pass.

| Measured operation | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| New personal/companion CA credentials and protected bundle round trip | Pass | Pass | Pass |
| OpenSSL 3.6.2 CMS signing/verification; tampering rejected | Pass | Pass | Pass |
| LibreSSL 3.3.6 S/MIME verification | Unsupported | Unsupported | Unsupported |
| Local TLS 1.3 client authentication | Pass | Pass | Pass |
| Local TLS 1.2 client authentication | Not supported | Not supported | Not supported |
| Live ODS QA, modern client / TLS 1.3 | HTTP 500: key unsupported | HTTP 500: key unsupported | HTTP 500: key unsupported |
| Live ODS QA, modern client / TLS 1.2 | `noCertficate` | `noCertficate` | `noCertficate` |

The macOS curl 8.7.1/LibreSSL 3.3.6 client returned exit 58, reporting an
unsupported algorithm while parsing the protected bundle. Its generic suggestion
to check the password does not establish a bad password: the same bundle and
password round-tripped with the selected modern backend. Do not try other
passwords, downgrade credentials, or silently replace ML-DSA with ECDSA.

These results bound this deployment and client versions. A compatible WebID
profile representation alone cannot upgrade a verifier's certificate parser.
Use a currently supported classical credential for a consumer that needs it,
with explicit user selection; keep an ML-DSA migration separate until the
consumer's end-to-end authentication has passed.

## Reproduce the offline tests

```sh
export YOUID_OPENSSL=/path/to/openssl-3.6-or-later
python3 scripts/test_mldsa_generation.py
```

Set `YOUID_LEGACY_OPENSSL` only when testing the documented legacy verifier
boundary. Run the RSA/ECDSA regression suite as well. Runtime keys, messages,
responses, passwords and live fixture URLs remain outside the published skill
and ZIP. Post-quantum certificate signatures do not establish post-quantum TLS
key exchange, S/MIME encryption, application security, or FIPS module validation.

## Other YouID tool boundaries

The legacy `verify_webid.sh` public-key query requires RSA modulus/exponent;
it is not an ML-DSA verifier. Use `validate_profiles.py` for local AKP/SPKI and
actual-certificate-SAN consistency, then a separately tested live verifier.
The T9 `http_signature.py` helper does not implement ML-DSA HTTP Message
Signatures; it rejects unsupported bundles clearly rather than falling back.
Credential generation does not extend its RSA/P-256/Ed25519 signing algorithms.
