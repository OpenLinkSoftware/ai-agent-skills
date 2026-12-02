# Delegated-agent S/MIME email

This workflow combines the verified native macOS signing/delivery route with
separate, live WebID delegation checks. It does not assume S/MIME recipients or
SMTP servers automatically understand WebID delegation.

## Select the agent, not the principal

Resolve the explicitly authorized sender, recipient, message and route. Select
the agent’s existing personal signing bundle and extract its URI SAN as the
agent WebID. Obtain the principal WebID from the user’s configuration. Identify
both parties by full WebID, and the signer by fingerprint/serial. A shared email
address or certificate common name does not establish which key is being used.

Use a **separate** secret-store service/account for the agent bundle. Resolve
principal and agent Keychain identifiers from runtime configuration; this public
skill contains no operator-specific identifiers. Read only the exact agent
entry through captured `security find-generic-password` output in memory.
Never substitute the principal password, overwrite either entry, or try nearby
credential names after a failure. Preserve any applicable credential-entry
handoff. For non-macOS clients use their configured protected credential store.

Validate the agent bundle’s private-key pairing, validity and email-signing
purpose. If it has an email SAN, match it to From; otherwise inspect the subject
email according to the client’s supported rules. Do not silently send From an
unrelated principal mailbox. Require an explicitly authorized and supported
sender arrangement when the selected agent certificate and requested From differ.

The verified agent certificate was directly self-signed, not issued by the
principal’s companion CA. For that case use the selected **agent public
certificate** as an explicitly pinned verification trust anchor. Match the exact
received signer certificate as well. This local pin does not install a system
trust anchor or establish trust for every recipient. For CA-issued agent
certificates use their actual issuer chain; never substitute the principal CA
merely because the agent acts for that principal.

## Verify live reciprocal WebID delegation before sending

Run the environment checker with `--delegated` and read only the relevant public
profiles. Fetch the explicitly selected WebID documents with normal HTTPS
verification and bounded timeouts. Resolve RDF identifiers against each document’s
actual public URL. Parse RDF: a text search or a link label alone is insufficient.

Use these vocabulary IRIs:

- `cert:` = `http://www.w3.org/ns/auth/cert#`
- `oplcert:` = `http://www.openlinksw.com/schemas/cert#`

Require both directions:

```text
principal-WebID oplcert:hasIdentityDelegate agent-WebID
agent-WebID     oplcert:onBehalfOf           principal-WebID
```

Also follow the agent’s `cert:key` resources and compare RSA `cert:modulus` and
`cert:exponent` to the agent certificate’s actual public key. The agent’s own
profile must publish that key. Check its republication in the principal’s profile
when the deployment uses inline delegate-key publication. Do not confuse the
principal’s newly rotated key with the unchanged delegated agent key.

Inspect available Turtle, JSON-LD and HTML representations, parsing RDFa and
embedded Turtle/JSON-LD separately as needed. Check POSH delegation links where
present. Record which representations were actually checked and any omissions
or inconsistent statements; do not claim cross-format consistency from one
combined text search. A document may contain several legitimate principals or
multiple keys: match the selected pair and signer exactly.

Use `rdflib` for Turtle/JSON-LD and `pyRdfa` (distributed as `pyRdfa3`) for RDFa;
standard HTML parsing can locate embedded data scripts. If a profile is missing,
unreachable, mismatched or only one-sided, stop the dependent delegated send and
report that evidence. Do not add delegation, rotate keys or publish profiles to
make the test pass without authorization; those are separate YouID operations.

Reciprocal profile statements establish the published delegation relationship,
not universal access rights. A remote certificate-verification service response
or an HTTP On-Behalf-Of header alone does not corroborate that relationship.
Any supplementary live mTLS verification must use the chosen service and the
agent certificate; report its result separately from the two-profile checks.

## Sign, deliver once, verify receipt

Follow [macos-sendmail-smime.md](macos-sendmail-smime.md) for native macOS delivery.
Use the **agent** key for S/MIME signing. Include an authorized agent display name
and, for a delegation test, the agent and principal WebIDs in the signed body.
This binds the intended identities to the signed content instead of relying only
on unsigned outer mail headers. Adding a made-up mail header is not a substitute
for signature or delegation verification.

Locally verify the complete outgoing S/MIME message with the agent’s actual
chain/pinned trust material and compare the exact signer certificate. Confirm
the intended decoded body, allowing canonical CRLF/LF text-line equivalence.
Submit once through native sendmail; preserve its unique Message-ID and status.
Do not resubmit an accepted message while waiting for synchronization.

Locate the recipient’s copy by exact Message-ID, verify its cryptographic S/MIME
signature, extract the actual signer, and compare that certificate’s DER bytes
or SHA-256 fingerprint to the selected agent certificate. Check the recovered
body, both WebIDs, sender and recipient. A valid principal signature does not
pass an agent-signer test, even if both certificates name the same mailbox.

Report separately: submission, actual delivery, received agent signature/key
match, signed-body identity match, principal-to-agent statement, agent-to-principal
statement, and published agent-key binding. State the trust anchor used without
suggesting the recipient application automatically trusts the agent. No email
should be sent merely to validate an edited skill or its environment checker.
