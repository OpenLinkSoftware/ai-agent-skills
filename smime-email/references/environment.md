# Operating environment and route readiness

Run `python3 scripts/environment_check.py --route ROUTE` before unlocking keys,
importing credentials or submitting mail. Add `--delegated` for WebID delegation;
use `--verification openssl` for offline received-signature verification on a
client route. Optional `--p12`, `--trust-anchor` and `--client-path` accept paths
from the current operator; no local defaults are bundled.

The checker is read-only: no sending, app launches, package installation, secret
retrieval, relay login, network probe, trust edits or service startup. It returns
JSON and exit 1 for missing required static dependencies; exit 0 means those
static dependencies were found, **not** that sending is ready. `ready_to_send`
remains false because the manual/runtime gates have not been satisfied.

| Route | Required local components | Additional runtime gates | Workflow status |
|---|---|---|---|
| `native-macos` | macOS, Python 3.10+, cryptography, OpenSSL, native sendmail/Postfix tools, Keychain access tool, active or loaded on-demand mail service | Personal bundle unlock, key/email/purpose checks, configured relay or intentional direct delivery, required SMTP authentication, appropriate TLS/peer verification and network access, recipient-mail access | Signing, delivery and received verification exercised |
| `thunderbird` | Installed Thunderbird or explicit client path; usable UI/control session | Configured sending account/SMTP, personal key import, issuer email trust, selected signer and successful client test, Digitally Sign enabled, received-message access | End-to-end workflow exercised on macOS; discover/test platform-specific UI elsewhere |
| `apple-mail` | Installed Mail.app or explicit client path; usable UI session | Sending account/SMTP, usable private identity in the appropriate certificate store, email trust, signing controls and received-message access | Installation detection only; signing/delivery integration must be established before use |
| `outlook` | Installed Outlook or explicit client path; usable UI session | Product/platform-specific S/MIME support, configured account, appropriate certificate store, policy/licensing if applicable, signing controls and received-message access | Installation detection only; do not infer support from product name or installation |

Thunderbird, Mail.app and Outlook do **not** need a local Postfix relay simply
because they send email; they ordinarily use their configured account transport.
Likewise, native sendmail does not require installing a desktop mail client.
OpenSSL is needed for the documented native preparation/verification route or
when offline verification is selected; it is not a prerequisite for every
client-managed signature check. The checker itself requires Python; UI-only
operation on a machine without Python requires equivalent manual checks.

For delegated verification add cryptography, rdflib and pyRdfa3 to the documented
Python implementation. Confirm HTTPS access to both public profiles and preserve
normal server-certificate verification. Missing packages are reported rather than
automatically installed. Standard-library HTML parsing can extract embedded data
scripts; actual RDF/RDFa parsing remains required.

A blank Postfix relayhost can be intentional direct delivery, so the checker
marks topology for review rather than imposing a relay. SASL-disabled operation
can also be appropriate for some topologies. Inspect the selected configuration,
not hardcoded hostnames. Tool presence does not prove relay reachability,
authentication, peer TLS trust, account policy or final delivery. Validate these
through the selected authorized route and report the exact failure. Do not read
SMTP password-map contents to perform a readiness check.

Application detection does not prove an account is configured or the user has
permission to send. Mail.app/Outlook are not verified routes in this skill until
their actual selected platform, client controls and end-to-end behavior are
established. Honor the user’s selected application; do not silently fall back to
another transport. A preflight check never authorizes an extra test message.
