# Native macOS sendmail/Postfix S/MIME workflow

Verified on December 1, 2026: a personal RSA certificate issued by its companion
CA signed a test to the authorized recipient. `/usr/sbin/sendmail` submitted it
to macOS Postfix, which relayed through the machine’s configured SMTP server.
The received copy was matched by exact Message-ID and its S/MIME signature
verified successfully against the public companion CA. A separate delegated-agent
run also verified the exact received agent signer and reciprocal public WebID
delegation; see [delegated-agent.md](delegated-agent.md).

Use this workflow when native macOS mail delivery is requested. S/MIME is
prepared with Python `cryptography`; **delivery** uses the native transport.
This is separate from Mail.app composing/signing and requires no Mail.app or
Thunderbird launch and no import of private keys into their stores.

## 1. Resolve identity and existing Keychain access

- Reuse the explicitly selected personal `cert.p12` and its companion public
  `ca.pem`. Confirm From matches the personal certificate’s email SAN, and note
  its serial/fingerprint. Select by exact bundle and serial, not common name.
  Do not use the CA private bundle (`ca.p12`) as the mail signer.
- Validate the credential chain as described in the parent S/MIME email skill.
  If YouID is available, its `scripts/validate_credentials.py` provides the
  additional bundle/companion-CA checks; this reference does not require a
  separate copy of that script.
- Resolve the existing bundle password from the operator’s configured Keychain
  service/account supplied by the operator. No service name, account name,
  credential path or relay is a built-in default. For a delegated identity,
  use its separate secret-store entry as described in [delegated-agent.md](delegated-agent.md).
  Capture `security find-generic-password -s SERVICE -a ACCOUNT -w` with Python
  `subprocess.run(..., capture_output=True, text=True, check=True, timeout=60)`.
  Keep the result in memory and allow time for a macOS access prompt. A timeout
  means access did not complete, not that the item is absent.
- Never print the password, put it in process arguments, dump the Keychain,
  persist it, or extract an unencrypted private key to disk. If the item is
  missing/empty or unlock fails, stop and resolve that specific item. Do not
  probe other credentials or restore historical plaintext-password fallbacks.
- If a new or replacement credential must be saved, follow the applicable
  credential-entry handoff. Reading an existing item does not imply permission
  to overwrite it or change its access controls.

## 2. Check the native transport

```bash
command -v sendmail
/usr/sbin/postconf mail_version relayhost smtp_sasl_auth_enable smtp_tls_security_level
/usr/sbin/postconf smtp_sasl_password_maps smtp_tls_CAfile
/usr/sbin/postqueue -p
plutil -p /System/Library/LaunchDaemons/com.apple.postfix.master.plist
launchctl print system/com.apple.postfix.master
```

Inspect settings and password-map **paths**, never the password-map contents.
Use the existing configured relay and authentication. Changing the relay,
credentials or TLS settings is separate configuration work, not an implicit
part of sending a test.

Use the machine’s configured relay (or an explicitly established direct-delivery
configuration), its required authentication, and an appropriate TLS policy.
Run the parent skill’s environment checker before unlocking a signer or sending.
A verified macOS run initially reported **mail system is down**, but
`com.apple.postfix.master` was loaded with `QueueDirectories` watching
`/var/spool/postfix/maildrop`. Submitting a message started it automatically.
Do not infer that manual `sudo postfix start` is needed merely because the
idle on-demand service is not running. If on-demand activation is unavailable,
resolve transport startup explicitly; do not silently change system services
or repeatedly queue the test. Avoid global queue flushing or deleting mail.

## 3. Prepare and locally verify one signed MIME message

Load the protected bundle directly into memory:

```python
key, cert, chain = pkcs12.load_key_and_certificates(p12_bytes, password.encode())
```

Use `cryptography.hazmat.primitives.serialization.pkcs7` with the leaf signer,
SHA-256, and **DetachedSignature** in **Encoding.SMIME**. Add the public issuer
chain to the signature so recipients have the companion CA certificate.
The successful preparation used this structure:

```python
# data is the complete inner MIME entity: Content-Type, transfer encoding,
# one empty line, and the intended body, with canonical CRLF line endings.
builder = pkcs7.PKCS7SignatureBuilder().set_data(data)
builder = builder.add_signer(cert, key, hashes.SHA256())
for issuer in chain or []:
    builder = builder.add_certificate(issuer)
signed = builder.sign(Encoding.SMIME, [pkcs7.PKCS7Options.DetachedSignature])
```

For arbitrary text use the standard `email` library with SMTP policy to build
the inner MIME entity and suitable transfer encoding; do not label non-ASCII
bytes as `7bit`. Add the authorized outer From, To and Subject, an RFC-compliant
Date, and a fresh unique Message-ID. Keep the generated S/MIME MIME headers in
the same outer header section: do not insert an extra blank line between your
outer headers and the S/MIME output. Preserve the signed bytes after preparation.
Write the resulting `.eml` with mode `0600`, and record its Message-ID separately.
Store no private key or password in the `.eml` or other artifacts.

Before submission, verify the **complete outgoing message**, not just a detached
signature blob:

```bash
openssl smime -verify -in signed-test.eml -CAfile /path/to/ca.pem -out verified-body.txt
```

Require exit zero and `Verification successful`, and check the verified body
matches the authorized message. Compare decoded text with CRLF/LF normalized
for line-ending equivalence; do not change the signed MIME bytes before verifying.
A self-signed companion CA works here as an
explicit verification trust anchor; this does not automatically establish trust
in another recipient’s mail client. This workflow signs without encrypting.

## 4. Submit exactly once through native sendmail

For the authorized single-recipient test, the verified invocation was:

```bash
/usr/sbin/sendmail -i -f "$FROM" "$TO" < signed-test.eml
```

`-i` prevents a dot-only body line terminating input. The envelope sender must
match the authorized From identity. Pass only intended envelope recipients;
resolve any additional recipients before submission.

Record the exit status and stderr. **Exit zero means accepted for submission,
not proven delivery.** Once accepted, do not resubmit just because a received
copy has not appeared. Track the existing Message-ID and queue state instead.

Inspect `/usr/sbin/postqueue -j` when available. Filter records to this test’s
recipient and submission window; use queue IDs and Message-ID for correlation
where available. Distinguish active/deferred status, relay acceptance, and actual
receipt. An empty queue alone does not prove delivery. Native unified logs can
be supplementary evidence, but the verified run had no matching log entries;
do not make logs a prerequisite when exact received-message evidence exists.
Stop and report concrete relay/TLS/authentication failures without weakening TLS
or switching delivery routes silently.

## 5. Verify the exact received message

1. Locate the received copy using the **exact generated Message-ID**, not the
   subject alone. Confirm From, recipient and expected body. The same test
   subject can occur repeatedly and earlier messages may be unsigned.
2. Read via the available authorized mailbox route. For local mailbox files,
   open read-only, use bounded reads and proper message boundaries, then parse
   the matching RFC message. Do not load an entire large mailbox or print other
   messages. No Thunderbird reopening is needed to read its already-synced
   mailbox file; respect any user restriction against reopening the app.
3. Require a signed MIME structure (`multipart/signed` with a PKCS#7 signature,
   or the corresponding opaque S/MIME signed form). Save the exact matching
   received `.eml` privately and run:

   ```bash
   openssl smime -verify -in received-test.eml -CAfile /path/to/ca.pem -signer received-signer.pem -out received-verified-body.txt
   openssl x509 -in received-signer.pem -noout -serial -fingerprint -sha256
   ```

4. Require exit zero and `Verification successful`. Verify the signature’s signer
   matches the selected personal certificate and its email; verify the recovered
   MIME body matches the intended content. Check by fingerprint/serial when
   several certificates share the name. Do not accept a different embedded signer
   merely because it chains to the same CA.
5. Report transport submission, delivery and received-signature verification
   separately. If the recipient mailbox is inaccessible, report the strongest
   observed transport evidence and leave received-signature verification pending.

The verified run completed all three: native sendmail accepted the submission,
the exact Message-ID appeared in the recipient’s received copy, and OpenSSL
verified that received S/MIME signature against the companion CA. A local-only
signature check, an unsigned received message, or a queued submission is not an
end-to-end signed-mail success. Updating this documentation does not authorize
sending another test.
