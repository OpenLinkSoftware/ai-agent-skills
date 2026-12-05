# Credential-generation compatibility

This contract applies to `generate_certificate.sh`, `generate_identity.sh`, and
the T1–T3 workflows. The owning application implementation is
`youid/src/certificate.js`: the email-enabled branch calls `genCACert`, then
`genCert` with that CA, and exports a separate CA PEM and PKCS#12.

## Modes

| Mode | Behavior | Private CA output |
|---|---|---|
| `self-signed` + email | Create a self-signed personal CA with a distinct key; issue a personal WebID/S/MIME certificate from it | `ca.p12` |
| `self-signed` without email | Directly self-sign a personal WebID certificate, matching the app's no-email branch | None |
| `direct-self-signed` | Explicitly retain the former skill behavior, including when email is present | None |
| `local-ca --ca-p12 FILE` | Issue using an existing CA's protected bundle, without copying its private key to the subject's output | None |
| `local-ca --ca-url URL` | Submit a CSR to the explicitly chosen signing service using the app's form contract | None |
| `letsencrypt` / `zerossl` | Existing ACME TLS workflows; do not assume an ACME TLS certificate permits S/MIME or preserves a URI SAN | None |

**Duration must be elicited for every generation. There is no default.** Ask
for a positive duration and units, then use `--validity-days N` / orchestrator
`-V N`, or `--validity-months N` / `-L N` for calendar months. The choice applies
to both newly created certificates. The app's fixed 60 days and a suggested
12-month duration are not defaults for this skill. Existing-CA issuance caps the personal certificate's lifetime at
the issuer's expiry and rejects expired, non-CA, or mismatched credentials.

Python 3 with `cryptography` (42 or later) is required for certificate generation, public-key metadata extraction, and credential validation.
The full identity workflow requires `rdflib`, `beautifulsoup4`, and `pyRdfa3` to parse and validate all public representations before delivery.
Do not overwrite or silently renew existing credentials: choose a fresh output
directory and obtain explicit authorization before replacing a deployed identity.

## Certificate fields and intentional improvements

- Elicit the algorithm before generation: RSA-2048, ECDSA P-256 or P-384, or ML-DSA-44/65/87.
  The CLI retains RSA as a compatibility default; agent workflows must not silently
  choose it. A new companion CA uses the same selected algorithm/curve with a
  distinct private key. Confirm this paired choice with the user. For a different
  issuer algorithm, explicitly select an existing CA bundle.
- RSA issuer signatures use SHA-512; P-256 issuers use ECDSA/SHA-256, P-384
  issuers use ECDSA/SHA-384. The issuer key determines the certificate signature
  algorithm, independently of the personal key. Ed25519 and ML-DSA use their intrinsic hashing; their X.509 signing API takes no external digest.
- Pass `--key-type rsa|ecdsa-p256|ecdsa-p384|ed25519|ml-dsa-44|ml-dsa-65|ml-dsa-87`, or orchestrator `-K TYPE`. Read [ML-DSA interoperability](mldsa-interoperability.md) for its parameter-set elicitation, OpenSSL 3.6+/cryptography 50+ requirements, protected bundle bridge and consumer limits.
  EC supports local modes and CSR issuance. Existing CA private keys are never
  copied to the personal output. ACME remains RSA-only and rejects other choices.
- ECDSA and ML-DSA personal keys have `digitalSignature` and no `keyEncipherment` or
  `keyAgreement`; they support signing. Do not advertise S/MIME encryption from
  these signing-only credentials. See [ECDSA interoperability](ecdsa-interoperability.md).
- CA: critical `CA:TRUE`, certificate-signing permission, a path-length limit of
  zero, and a separate protected private bundle. Do not install `ca.p12` in a
  mail client; import the **public** CA certificate for email trust.
- Personal: critical `CA:FALSE`, `digitalSignature`, RSA `keyEncipherment` when
  email is supplied, explicit `clientAuth` and (with email) `emailProtection`.
  Preserve the application's legacy Netscape client/email certificate-type hint.
- SAN preserves the WebID URI and adds an `rfc822Name` email SAN. The application
  currently puts only the URI in SAN and the email in Subject; the additional
  email SAN improves S/MIME interoperability without replacing the WebID.
- CA usage includes both client authentication and email when applicable, so it
  does not block the personal certificate's WebID-TLS use. This intentionally
  broadens the app's email-only CA EKU to match its dual-purpose personal cert.
- Key Usage extensions are critical; serial numbers are random positive values.
  These are intentional improvements over the app's timestamp serial numbers
  and noncritical Key Usage. Ed25519 support from the existing skill is retained;
  its S/MIME client interoperability is not established by the RSA tests.

## Files and secrets

Email-enabled default output:

```
cert.pem          personal certificate
cert.crt          same certificate, DER
cert.p12          personal private key + certificate + public issuer chain
ca.pem, ca.cer    public CA chain (PEM)
ca.p12            new personal CA private key + certificate
cert-chain.pem   personal certificate followed by public issuer chain
cert_data.json    public metadata; ca_cert_url resolves to ca.pem
```

PKCS#12 files have mode `0600`. Unencrypted keys are not retained. Read the new
bundle password from `YOUID_P12_PASSWORD` or `--password-file`. The positional
password argument and documented compatibility default remain available, but
agent workflows must use environment/file input and never print passwords.
Existing CA password: `YOUID_CA_PASSWORD` or `--ca-password-file`.

For a complete identity bundle use `generate_identity.sh`:
`-M local-ca -A /path/ca.p12 -F /path/ca-password-file`, or
`-M local-ca -U <explicit-service-url>`. Password files and CA inputs remain
outside generated public profiles. Do not publish private `.p12` bundles without
specific authorization for that file and destination.

## CSR service contract

The application sends an HTTP POST with form fields `csr` (PEM) and `cip=sha256`.
The successful JSON response has `retcode="0"`, `data` (URL-encoded personal
certificate PEM), and `ca_data` (URL-encoded issuer-chain PEM). The skill uses the
same contract, with an explicit URL, normal HTTPS verification, response/key/SAN
checks and final chain validation. A localhost fake issuer exercises this
protocol in the test suite; no production issuer is called by validation.

Unlike the app's hardcoded endpoint, no remote CA is selected automatically.
Select the actual issuing service with the user before submitting an identity
or CSR. Inspect actual issuance rather than assuming a provider honored the CSR.

## Required validation

Before delivery run:

```bash
python3 scripts/validate_credentials.py /path/to/new-output
python3 scripts/validate_profiles.py /path/to/new-output
python3 scripts/test_certificate_generation.py
python3 scripts/test_ecdsa_interop.py
```

The first command verifies final certificates and private-key pairing, validity,
WebID/email SAN, EKU, distinct CA/subject keys, PKCS#12 chains, and OpenSSL
`smimesign` and `sslclient` purposes; RSA email credentials additionally check `smimeencrypt`. Public key metadata (algorithm, curve, coordinates, and SPKI PEM) must match the actual certificate. It is automatically run for local credential modes by
`generate_identity.sh` before rendering profiles. ACME retains its separate
provider-chain checks; live ACME issuance is not exercised by the offline suite. Missing companion CA files in
the email-enabled default mode are a failure, not a successful simplified run.

The suite uses disposable identities to check successful S/MIME signing and
trusted verification, rejection of tampering, no-email and Ed25519 generation,
explicit day/calendar-month lifetimes, mandatory duration input, existing CA issuance, CSR-service responses, bad passwords,
wrong returned keys, and refusal to overwrite credentials.

Validate full-profile RDF syntax and existing public-key/delegation consistency
gates as well. Packaging must include the new backend and validators.

Successful OpenSSL checks do **not** establish Thunderbird trust or prove an
email was sent. Mail-client import, CA trust, signing selection, and a real send
are separate authorized tasks. Do not restart or reopen Thunderbird without the
user's authorization.

For Thunderbird import, email trust, signer selection, and received-message
verification, read [thunderbird-smime.md](thunderbird-smime.md). The public CA
belongs under Authorities; its private `ca.p12` stays outside the mail client.

For an authorized test through the native macOS mail transport, read
[macos-sendmail-smime.md](macos-sendmail-smime.md). Local signature validation,
transport submission, delivery and received-signature verification are separate
checks; do not report one as evidence of another.

Mail operations are maintained by the companion [smime-email skill](../../smime-email/SKILL.md).
The local mail-reference paths above are compatibility links; YouID owns only
credential preparation and WebID publication, not mail-client or transport logic.
