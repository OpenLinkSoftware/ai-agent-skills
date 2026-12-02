# Thunderbird S/MIME import, signing, and verification

This workflow was verified in Thunderbird Beta on macOS on December 1, 2026,
using an RSA personal certificate issued by a distinct self-signed personal CA.
Menu labels can differ across versions. Credential generation, mail-client
configuration, and sending are separate actions: perform only those authorized
by the user. Respect any instruction against reopening or restarting Thunderbird.

## Import the correct files

1. Validate the selected bundle using the parent skill’s credential checks
   (or YouID’s `scripts/validate_credentials.py` when available) and note
   the personal certificate and CA serial numbers, SHA-256 fingerprints, email,
   and validity dates. Use the exact output folder to avoid importing an older
   certificate with the same name.
2. Open the sending account’s **Account Settings → End-To-End Encryption →
   Manage S/MIME Certificates**.
3. Under **Your Certificates**, import **`cert.p12`**, the personal private key,
   personal certificate, and public issuer chain. Complete any bundle-password
   or Thunderbird Primary Password prompt through the permitted credential
   workflow. Where computer-control rules require a credential-change handoff,
   the user completes private-credential entry and submission; do not bypass the
   handoff with a different import mechanism.
4. Under **Authorities**, import **`ca.pem`**, the public companion CA certificate.
   Check **Trust this CA to identify email users**. Leave website trust unchecked
   unless separately requested. Match the CA identity/fingerprint to the generated
   public CA before granting trust.

**Do not import `ca.p12` into Thunderbird.** It contains the CA private key and
belongs in protected issuer storage. The mail client needs the personal private
key and the public CA certificate only.

If `ca.p12` was imported accidentally, the CA can appear under Your Certificates,
and importing `ca.pem` can report that the certificate is already installed while
email signing still fails with `SEC_ERROR_UNKNOWN_ISSUER`. In the verified run,
the user removed that exact CA entry from Your Certificates (retaining the
protected `ca.p12` backup and the personal certificate), then importing `ca.pem`
under Authorities exposed the email-trust prompt and resolved the failure.
Identify the CA by serial/fingerprint, not name alone. Removal is a private
credential change: follow applicable handoff/deletion requirements. Do not delete
other certificates or private keys, and do not change trust on an unrelated old CA.

## Select and test the personal signer

1. In the sending account’s End-To-End Encryption settings, use **Select** beside
   **Personal certificate for digital signing**. Choose the new personal
   certificate by serial number and validity, with an email matching the From
   address. Never select the CA as the signer. Reuse a correct existing selection.
2. Click **Test**. Proceed only when Thunderbird reports:
   “The certificate passed the test and can be used for email signing.”
3. If it reports an unrecognized issuer, check the correct public CA’s email
   trust and the personal certificate’s issuer chain. Do not treat a successful
   OpenSSL test as evidence that Thunderbird’s own trust configuration passed.
   Avoid repeated send attempts while the signing test fails.

Selecting an encryption certificate is optional for a signing-only request.
Do not enable message encryption or global automatic signing unless requested.

## Send and verify the received signature

1. Compose the authorized recipient, subject, and message from the intended
   account. A test request does not authorize sending private bundles or passwords.
2. Open the composition **S/MIME** menu and enable **Digitally Sign**. Reopen the
   menu and verify that **S/MIME** and **Digitally Sign** are checked. Keep
   **Encrypt** off for a signing-only test. Selecting a certificate in account
   settings alone does not turn signing on for the composed message.
3. Send once and observe completion. Stop on errors; do not silently retry with
   signing disabled. If user interaction changes the current window or state,
   reobserve before acting and check whether a send already occurred.
4. Inspect the newly received message, distinguishing it from earlier messages
   with the same subject using time, sender, recipient, and where available its
   Message-ID. When the recipient mailbox is unavailable, report send acceptance
   separately and leave received-signature verification unconfirmed.
5. Open **S/MIME Good signature → Message Security**. Verify **Message Is Signed**,
   the valid-signature/unaltered-content statement, the intended signer email,
   and the expected companion CA issuer. Inspect **View Signature Certificate**
   when needed to match the exact new certificate.
6. Only report a verified signed test when this received-signature evidence is
   present. Message delivery, matching body text, a closed compose window, or an
   account-level certificate test alone is insufficient. If an unsigned test was
   already delivered, disclose it and distinguish the subsequent signed copy.

In the verified run, the received message displayed **S/MIME Good signature** and
Message Security confirmed a valid signature by the personal identity, issued by
its companion CA. The message was signed and unencrypted.

## WebID check

The personal certificate preserves the WebID as a URI Subject Alternative Name,
and has the email address as an `rfc822Name` SAN. Inspect public fields without
extracting private keys:

```bash
openssl x509 -in /path/to/output/cert.pem -noout -ext subjectAltName
```

A URI SAN establishes that the certificate contains the WebID. It does not alone
prove live WebID-TLS verification: the dereferenced public WebID profile must also
publish the matching new public key. S/MIME signature verification is a separate
check from that profile/key-binding check.
