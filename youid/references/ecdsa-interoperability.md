# ECDSA credentials and interoperability

## Elicit before generating user credentials

Collect the identity and destination, then explicitly ask for:

1. **Algorithm:** RSA-2048, ECDSA P-256 or ECDSA P-384. Explain that deployed
   WebID-TLS verifiers can be RSA-only. Ed25519 remains a specialist option;
   its mail-client interoperability is unverified.
2. **CA workflow:** a new companion CA, an explicitly selected existing CA, or
   directly self-signed personal credentials. A new companion CA has a distinct
   key using the selected algorithm/curve. Confirm that paired choice. To use a
   different issuer algorithm, select an existing CA bundle explicitly.
3. **Duration and units:** apply the chosen lifetime to both newly generated
   certificates. Existing issuers cap the personal certificate's expiry.
4. **Profile style** for a complete identity bundle, and any intended publication
   or mail-client installation. Those actions require their own authorization.

Reuse choices explicitly supplied for this generation. Do not re-ask answered
questions or treat a previous generation's choices as permanent defaults.
Disposable automated test fixtures use explicit test parameters and do not
replace the user's identity, credentials or trust stores.

## Commands and certificate semantics

Use `generate_certificate.sh --key-type ecdsa-p256` or `ecdsa-p384`; the full
profile command accepts `generate_identity.sh -K ecdsa-p256` or `-K ecdsa-p384`.
Supply the elicited duration (`--validity-months N` / `-L N`, or day equivalents).
Passwords remain environment/file inputs described in credential-generation.md.

ECDSA works in the local issuance modes, including the explicitly selected CSR
service contract. Check what a real service actually issues. ACME paths remain
RSA-only and reject EC selections rather than silently returning RSA.

A new companion CA and its personal certificate use different keys. The CA has
`CA:TRUE`, `keyCertSign`, and `crlSign`; the personal certificate has `CA:FALSE`,
`digitalSignature`, `clientAuth`, and email SAN/`emailProtection` when requested.
ECDSA personal signing keys do not assert `keyEncipherment` or `keyAgreement`.
They do not provide an S/MIME encryption credential. ECDSA in CMS is described
in [RFC 5753](https://www.rfc-editor.org/info/rfc5753/).

The issuer controls the certificate-signature algorithm: a P-256 issuer uses
ECDSA/SHA-256, P-384 uses ECDSA/SHA-384, RSA uses SHA-512. Thus an EC personal
key issued by an RSA CA still has an RSA certificate signature. Display and
validate the personal-key algorithm separately from the issuer signature.

## Algorithm-aware public profiles

All public keys include public JWK and SPKI PEM. EC JWKs carry `kty=EC`, `crv`
(`P-256` or `P-384`), and fixed-width base64url `x`/`y` coordinates. They never
contain a private `d` member. EC nodes use `sec:JsonWebKey2020`,
`sec:publicKeyJwk` with `rdf:JSON`, and `sec:publicKeyPem`. These published
[community vocabulary terms](https://w3c-ccg.github.io/lds-jws2020/) are an
extension for algorithm-aware consumers, not a new WebID-TLS standard.

RSA retains `cert:RSAPublicKey`, `cert:modulus` as `xsd:hexBinary`, and
`cert:exponent` as `xsd:int`, alongside its public JWK/SPKI. Non-RSA keys never
emit fake or empty RSA parameters. Existing Nostr Multikeys remain separate.

The certificate's actual SAN WebID has a `cert:key` binding in each profile.
`validate_credentials.py` checks the protected bundle against its certificate,
public metadata, issuer, lifetime and usages. `validate_profiles.py` compares
that certificate key against standalone and embedded Turtle/JSON-LD/RDFa,
including the card, curve/coordinates and SPKI. This is automatically gated by
`generate_identity.sh`. Dependencies: `cryptography`, `rdflib`, `beautifulsoup4`,
and `pyRdfa3`. A missing dependency stops full generation before key creation.

The legacy delegation patch helper and legacy HTTP-message-signature resolver
still assume RSA public profile parameters. Do not use those helpers as evidence
that EC delegation or P-384 HTTP Message Signatures interoperate. Preserve
existing delegation material when publishing; test reciprocal delegation and
remote acceptance independently for any EC migration.

## Reproducible local checks

```sh
python3 scripts/test_certificate_generation.py
python3 scripts/test_ecdsa_interop.py
```

For cross-engine S/MIME, set `YOUID_OPENSSL` and `YOUID_INTEROP_OPENSSL` to the
chosen crypto executables. Without the second executable, the suite tests one
engine and must not be described as a cross-engine result. Test executables and
Python dependencies must be available in the same environment as the scripts.
The tests use temporary files and loopback HTTP/TLS servers, requiring permission
to open local test connections. Test-only plaintext private keys stay in their
private temporary directory and are never packaged or uploaded.

Verified on 2026-12-03:

| Check | P-256 | P-384 |
|---|---|---|
| Distinct companion CA/private bundles and trusted issuer chain | Pass | Pass |
| ECDSA issuer's curve-appropriate signature digest | Pass | Pass |
| S/MIME sign/verify between LibreSSL 3.3.6 and OpenSSL 3.6.2, both directions | Pass | Pass |
| Tampered signed content rejected by both engines | Pass | Pass |
| Existing EC issuer signing an RSA personal certificate | Pass | Pass |
| Default, Premium and Dark profiles; standalone and embedded key consistency | Pass | Pass |
| Wrong curve in a profile and wrong coordinate in metadata rejected | Pass | Pass |
| TLS 1.2 and TLS 1.3 client authentication with the issued EC key | Pass | Pass |
| Local JWK-aware verifier fetches SAN profile, binds key; altered binding rejected | Pass | Pass |
| Live ODS QA with URIBurner-hosted generated profiles and TLS 1.2 | Pass | Pass |
| Returned WebID/SAN and displayed certificate SHA-1 digest match the presented credential | Pass | Pass |
| Live ODS QA rejects a fresh credential whose public SAN profile advertises another key, with no matching certificate binding | Pass | Pass |

The local TLS test uses a deliberately JWK-aware test verifier. It demonstrates
TLS possession and dereferenced profile binding, not acceptance by a deployed
WebID-TLS service. The [WebID-TLS draft](https://www.w3.org/2005/Incubator/webid/spec/tls/)
illustrates RSA modulus/exponent lookup; EC-capable consumers need an explicit
key-representation agreement. Do not label local validation as a remote pass.

Thunderbird, Mail and Outlook EC imports, trusted signing, real delivery, and
received signatures have not been tested by this suite. These are separate
mail workflows, with explicit authorization, using the smime-email skill.

## Live ODS QA verification

On 2026-12-03, disposable P-256 and P-384 identities, plus an RSA control,
were published in a separate public URIBurner test collection. All 20 public
files per positive identity were anonymously downloaded and compared byte for
byte with the validated generated output. Private personal and CA bundles
remained local. No existing identity or trust store was changed.

Each positive credential completed the live ODS QA flow at
`https://ods-qa.openlinksw.com:5443/webid/?go=Verify&expiration=true` over TLS 1.2.
The verifier returned the exact expected SAN WebID and its matching certificate
SHA-1 digest. HTTPS server-certificate verification was enabled. The RSA control
also passed. Separate fresh negative credentials for both EC curves had public
SAN profiles advertising another key, without a matching certificate binding.
ODS QA rejected both with `error=notVerified`, while returning the correct
fingerprint of each presented negative credential. This establishes acceptance of these complete generated profiles
by that ODS QA deployment; the response does not identify whether it used JWK,
SPKI or another certificate-binding representation in the profile. It does not
establish acceptance by every WebID-TLS implementation.

To repeat with an explicitly authorized public destination:

1. Generate fresh disposable credentials with the actual public SAN WebID,
   explicit test duration, algorithm and CA mode. Keep bundles and passwords
   outside the publication tree.
2. Publish only public profiles, public certificates and required assets. Verify
   anonymous access, exact response bytes and the generated profile key binding.
   A successful authenticated upload alone is insufficient.
3. Call the ODS QA entry point with the selected PKCS#12 client credential,
   expiry checking and normal HTTPS verification. Follow its actual HTTPS
   redirects; the verifier URL without its callback can show documentation
   instead of performing verification. Use TLS 1.2 for this tested flow.
4. Parse the final callback URL. Require HTTP success, no error parameter, the
   exact expected `webid` and `san`, and the displayed `sha1` matching the
   presented certificate. Record transport failure, rejection and success
   separately. Never equate an HTTP 200 with identity verification.
5. Keep raw responses and runtime identities outside the public skill package.
   Publish only a generic result and verification procedure. Recheck public
   profile access before attributing a later failure to an algorithm.

For a negative check, use a separate fresh disposable credential whose public
SAN profile contains another key and no matching certificate/fingerprint binding.
Require rejection (`error=notVerified` in this deployment) and correlate the
returned digest with the presented negative credential. Do not modify a deployed
user identity or call a malformed positive profile a successful verification.

These live tests exercised the HTML SAN profiles. Public-file byte verification
does not establish successful host-side RDF graph ingestion or content
negotiation for every companion representation. Investigate hosting/loader errors
separately; do not attribute them to the credential algorithm.
