---
name: smime-email
description: >
  Prepare, send, and verify S/MIME digitally signed email using existing personal or delegated-agent
  X.509 credentials. Use for signed-mail tests, Thunderbird S/MIME certificate
  import and email trust, native macOS sendmail/Postfix delivery, secure Keychain
  unlock, and received-signature verification. Route credential generation,
  renewal, companion CA creation, WebID profiles, and delegation to YouID when
  available. Does not imply support for message encryption or ordinary unsigned
  email drafting.
---

# S/MIME Email

Version: 1.1.0

Own the mail operation: select the intended signer, configure the requested
mail route, sign the authorized message, submit once, and verify the received
signature. Work with any suitable existing S/MIME credential; YouID-generated
personal/companion-CA bundles are one supported source.

## Establish the authorized operation

Resolve the From identity, intended envelope recipients, subject, body, delivery
route, certificate bundle, and received-mail access from the user or existing
session. Honor authorization already given; do not repeatedly ask for the same
send approval. Preparation alone does not authorize transmission. Do not add
recipients, attach private bundles, switch identities or routes, encrypt the
message, change account-wide defaults, or send another test implicitly.

- **Thunderbird requested:** read [the Thunderbird workflow](references/thunderbird-smime.md).
- **Native macOS transport requested:** read [the sendmail/Postfix workflow](references/macos-sendmail-smime.md).
- **Route unspecified:** use an explicitly established session route; otherwise
  elicit it. Do not infer that Mail.app and native sendmail/Postfix are the same
  route. The verified native route prepares S/MIME separately and uses the system
  transport; a Mail.app-specific signing workflow is not established here.
- **Other transport requested:** honor it only through its actual available
  capabilities. Separate proven signing and delivery behavior from unsupported
  or untested integration; never claim this skill verified that route.

Respect restrictions against launching/reopening/restarting an app. Require
credential-entry handoffs or other confirmations when the active computer-control
policy calls for them; do not bypass a handoff with another import mechanism.

## Environment preflight

Before credential access or delivery, read [environment.md](references/environment.md)
and run `python3 scripts/environment_check.py --route ROUTE`; add `--delegated`
when applicable. Resolve missing requirements and manual account/SMTP/trust gates.
The checker sends nothing and reads no passwords. Its successful exit verifies
static dependencies only, never permission to send or actual delivery. It detects
Mail.app and Outlook but does not claim a verified integration for those clients.

## Delegated-agent identities

When the user selects an agent acting for a principal, read
[delegated-agent.md](references/delegated-agent.md) in addition to the selected
transport reference. Use the agent’s distinct signing bundle and secret-store
entry, verify reciprocal published delegation and the exact agent key, then
verify the received signature as that agent. Sharing a mailbox with the principal
does not make the two certificates interchangeable. Do not infer delegation from
S/MIME signature validity alone.

## Public-package boundary

This skill contains generic instructions, code and reserved example domains only.
Resolve all names, WebIDs, mail addresses, certificate paths, secret-store item
identifiers, relays and mailbox locations from the current operator at runtime.
Keep local profiles, messages, private keys, passwords, fingerprints, user-specific
configuration and live-test evidence outside the published directory and ZIP.
Do not copy runtime logs or configuration into this package when recording a test.

## Credential preparation and YouID integration

Use the selected **personal** certificate and private key, never the CA private
key. Match the certificate email SAN (or the applicable subject email) to From;
identify the exact certificate by fingerprint/serial where names repeat.
Check validity, key pairing, issuer chain and suitability for email signing.
For a YouID bundle, use the leaf `cert.p12` and public `ca.pem`; keep `ca.p12`
in protected issuer storage outside the mail client.

When the certificate files are available, a useful public-certificate check is:

```bash
openssl verify -purpose smimesign -CAfile /path/to/ca.pem /path/to/cert.pem
openssl x509 -in /path/to/cert.pem -noout -serial -dates -ext subjectAltName
```

Use the actual trust chain for an externally issued certificate. Do not require
a companion private CA bundle from an external issuer. Load a protected PKCS#12
into memory to check its private-key/public-certificate pairing; never extract a
plaintext private key to disk for these supported routes. If an existing
certificate has no EKU, do not reject it solely for that omission; use the
certificate-purpose and actual client checks. An explicitly restrictive EKU
must permit email signing. A locally verified signature does not establish a
recipient’s trust configuration or prove delivery.

If credentials are missing, expired, unsuitable, or explicitly requested for
renewal, use the companion [YouID skill](../youid/SKILL.md) when installed.
YouID owns duration elicitation, credential/CA generation, certificate validation,
WebID public-key publication and delegation preservation. If unavailable, ask
for suitable credentials or install YouID as authorized; do not silently generate
or publish credentials inside this mail workflow. Generating new credentials
requires a duration choice, not an assumed lifetime.

Resolve the selected bundle’s password through the configured secret store.
For macOS, read the exact existing Keychain service/account with captured
subprocess output. No operator-specific secret-store identifiers are bundled. Never print a secret, pass it in logged process
arguments, dump the store, overwrite a credential, or revive a plaintext fallback.
A secure-store authorization timeout differs from a missing credential.

## Evidence required for completion

Treat these as separate results:

1. **Signer ready:** correct personal certificate, matching key/email, valid
   chain/purpose, and any required client-side certificate test passes.
2. **Message signed:** the exact intended MIME message has a valid S/MIME
   signature by that selected certificate. Thunderbird additionally requires
   Digitally Sign enabled on the composed message; selecting a certificate alone
   is insufficient.
3. **Submitted:** the transport accepted one submission. Preserve the generated
   Message-ID and queue correlation. Do not resubmit an accepted message to
   compensate for delayed delivery.
4. **Delivered:** the exact Message-ID appears in the intended recipient’s
   received message, or report the narrower relay-acceptance evidence available.
5. **Received signature verified:** the received MIME signature validates,
   the actual signer matches the selected certificate/email, and the recovered
   body matches the authorized content. Distinguish cryptographic validity from
   receiver trust. Use the public CA explicitly as the verification trust anchor
   for a personal self-signed CA; do not imply every recipient automatically
   trusts that CA.

If a check fails, preserve its evidence, stop dependent actions, and resolve the
specific error. Do not disable signing or TLS, modify unrelated trust, flush or
purge other queued mail, or claim success from an empty queue. Where received
mail cannot be accessed, report submission/relay acceptance accurately and leave
received-signature verification pending. Repeated test subjects and older
unsigned copies must not be mistaken for the current test.

## Verified scope

The Thunderbird and native macOS workflows were exercised on December 1, 2026
with a YouID-issued RSA personal certificate and distinct companion CA. Both
produced received signed messages whose signatures verified. The native test
also passed exact signer-certificate and intended-body checks; altering its
received body caused verification to fail. These observations establish the
recorded routes, not every certificate algorithm, mail application, relay or
recipient trust store. Skill creation and documentation updates do not authorize
another live message.

A delegated-agent native macOS test additionally verified the received agent
signer and signed WebIDs, both reciprocal public delegation statements, and the
agent-key binding in the principal and agent profiles. These generic observations
contain no operator-specific credential identifiers or live-message evidence.
