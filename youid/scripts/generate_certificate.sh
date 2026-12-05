#!/bin/bash
#
# YouID Certificate Generator
# Generates an X.509 certificate bound to a WebID URI (Subject Alternative Name).
# App-compatible personal CA + email certificate, direct self-signing, local CA, and ACME modes.
# Outputs .pem, .crt (DER), .p12 files and cert_data.json with extracted fields.
#
# Usage (self-signed, positional args — backward compatible):
#   ./generate_certificate.sh <common_name> <webid_uri> [email] [org] [country] [state] [password] [output_dir] [validity_days]
#
# Usage (named args, all modes):
#   ./generate_certificate.sh --mode self-signed|direct-self-signed|local-ca|letsencrypt|zerossl \
#       --common-name <name> --webid <uri> \
#       [--email <email>] [--org <org>] [--country <country>] [--state <state>] \
#       [--password <password>] [--output-dir <dir>] [--validity-days <days>] \
#       [--key-type rsa|ecdsa-p256|ecdsa-p384|ed25519|ml-dsa-44|ml-dsa-65|ml-dsa-87]   (ed25519: self-signed only; required for Cloudflare Web Bot Auth) \
#       [--password-file <file>] [--ca-p12 <file>] [--ca-password-file <file>] [--ca-url <url>] \
#       [--acme-domain <domain>] [--acme-email <email>] [--zerossl-api-key <key>] \
#       [--acme-staging]
#
# Output:
#   {output_dir}/cert.pem        — PEM-encoded X.509 certificate
#   {output_dir}/cert.crt        — DER-encoded X.509 certificate
#   {output_dir}/cert.p12        — PKCS#12 bundle (cert + key, password-protected)
#   {output_dir}/cert_data.json  — Extracted fields for template filling
#   {output_dir}/ca.pem, ca.cer  — public issuer chain (email self-signed / local-ca)
#   {output_dir}/ca.p12          — separate new personal CA credential (email self-signed only)
#   {output_dir}/cert-chain.pem  — personal certificate plus issuer chain
#   {output_dir}/ca.cer          — public CA certificate (ACME modes)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Source acme helper for ACME modes
source "$SCRIPT_DIR/acme_helper.sh"

# ---- Defaults ----
MODE="self-signed"
CN=""
WEBID=""
EMAIL=""
ORG=""
COUNTRY=""
STATE=""
PASSWORD="${YOUID_P12_PASSWORD:-youid}"
OUT_DIR="./youid-output"
VALIDITY_DAYS=""
ACME_DOMAIN=""
ACME_EMAIL=""
ZEROSSL_API_KEY=""
ACME_STAGING=0
KEY_TYPE="rsa"
OPENSSL_BIN="${YOUID_OPENSSL:-openssl}"
CA_P12=""
CA_PASSWORD_FILE=""
CA_URL=""
PASSWORD_FILE=""

# ---- Parse arguments ----
if [ $# -eq 0 ]; then
    echo "Usage: $0 <common_name> <webid_uri> [options]"
    echo "       $0 --mode <type> --common-name <name> --webid <uri> [options]"
    exit 1
fi

# Check if first arg is a flag (named-arg mode)
if [[ "$1" == --* ]]; then
    # Named argument mode
    while [ $# -gt 0 ]; do
        case "$1" in
            --mode) MODE="$2"; shift 2 ;;
            --common-name) CN="$2"; shift 2 ;;
            --webid) WEBID="$2"; shift 2 ;;
            --email) EMAIL="$2"; shift 2 ;;
            --org) ORG="$2"; shift 2 ;;
            --country) COUNTRY="$2"; shift 2 ;;
            --state) STATE="$2"; shift 2 ;;
            --password) PASSWORD="$2"; shift 2 ;;
            --output-dir) OUT_DIR="$2"; shift 2 ;;
            --validity-days) VALIDITY_DAYS="$2"; shift 2 ;;
            --validity-months) VALIDITY_DAYS="months:$2"; shift 2 ;;
            --password-file) PASSWORD_FILE="$2"; shift 2 ;;
            --ca-p12) CA_P12="$2"; shift 2 ;;
            --ca-password-file) CA_PASSWORD_FILE="$2"; shift 2 ;;
            --ca-url) CA_URL="$2"; shift 2 ;;
            --openssl) OPENSSL_BIN="$2"; shift 2 ;;
            --key-type) KEY_TYPE="$2"; shift 2 ;;
            --acme-domain) ACME_DOMAIN="$2"; shift 2 ;;
            --acme-email) ACME_EMAIL="$2"; shift 2 ;;
            --zerossl-api-key) ZEROSSL_API_KEY="$2"; shift 2 ;;
            --acme-staging) ACME_STAGING=1; shift ;;
            --help|-h) sed -n '8,31p' "$0"; exit 0 ;;
            *) echo "Unknown option: $1"; exit 1 ;;
        esac
    done
else
    # Positional argument mode (backward compatible, self-signed only)
    CN="$1"
    WEBID="$2"
    EMAIL="${3:-}"
    ORG="${4:-}"
    COUNTRY="${5:-}"
    STATE="${6:-}"
    PASSWORD="${7:-${YOUID_P12_PASSWORD:-youid}}"
    OUT_DIR="${8:-./youid-output}"
    VALIDITY_DAYS="${9:-}"
    MODE="self-signed"
fi

# ---- Validation ----
export YOUID_OPENSSL="$OPENSSL_BIN"
if [ -n "$PASSWORD_FILE" ]; then
    PASSWORD=$(cat "$PASSWORD_FILE")
fi
if [ -z "$VALIDITY_DAYS" ]; then
    echo "Error: elicit certificate duration and supply --validity-days or --validity-months" >&2; exit 1
fi
LIFETIME_NUMBER="${VALIDITY_DAYS#months:}"
case "$LIFETIME_NUMBER" in
    ''|*[!0-9]*|0) echo "Error: duration must be a positive integer" >&2; exit 1 ;;
esac

case "$MODE" in
    self-signed|direct-self-signed|local-ca|letsencrypt|zerossl) ;;
    *) echo "Error: unknown certificate mode" >&2; exit 1 ;;
esac
if [ "$MODE" != "local-ca" ] && { [ -n "$CA_P12" ] || [ -n "$CA_URL" ] || [ -n "$CA_PASSWORD_FILE" ]; }; then
    echo "Error: CA inputs require local-ca mode" >&2; exit 1
fi

if [ -z "$CN" ] || [ -z "$WEBID" ]; then
    echo "Error: --common-name and --webid are required"
    exit 1
fi

if [[ ! "$KEY_TYPE" =~ ^(rsa|ecdsa-p256|ecdsa-p384|ed25519|ml-dsa-44|ml-dsa-65|ml-dsa-87)$ ]]; then
    echo "Error: --key-type must be rsa, ecdsa-p256, ecdsa-p384, ed25519, ml-dsa-44, ml-dsa-65 or ml-dsa-87"
    exit 1
fi
if [ "$KEY_TYPE" = "ed25519" ] && [ "$MODE" != "self-signed" ] && [ "$MODE" != "direct-self-signed" ]; then
    echo "Error: --key-type ed25519 is supported for --mode self-signed only"
    exit 1
fi

python3 -c 'from cryptography import x509; from cryptography.hazmat.primitives.serialization import pkcs12' || {
    echo "Error: install cryptography for this Python interpreter before certificate generation" >&2
    exit 1
}

if { [ "$MODE" = "letsencrypt" ] || [ "$MODE" = "zerossl" ]; } && [ "$KEY_TYPE" != "rsa" ]; then
    echo "Error: ACME workflows currently support RSA only" >&2; exit 1
fi

if [ "$MODE" = "letsencrypt" ] || [ "$MODE" = "zerossl" ]; then
    if [ -z "$ACME_DOMAIN" ]; then
        ACME_DOMAIN=$(echo "$WEBID" | python3 -c "
import sys, urllib.parse
uri = sys.stdin.read().strip()
parsed = urllib.parse.urlparse(uri)
host = parsed.hostname or ''
print(host)
" 2>/dev/null || echo "")
        if [ -z "$ACME_DOMAIN" ]; then
            echo "Error: --acme-domain is required for ACME modes (could not parse from WebID)"
            exit 1
        fi
        echo "  ACME domain inferred from WebID: $ACME_DOMAIN"
    fi
    if [ "$MODE" = "zerossl" ] && [ -z "$ZEROSSL_API_KEY" ]; then
        echo "Error: --zerossl-api-key is required for ZeroSSL mode"
        exit 1
    fi
    if [ -z "$ACME_EMAIL" ]; then
        ACME_EMAIL="${EMAIL:-contact@${ACME_DOMAIN}}"
        echo "  ACME email inferred: $ACME_EMAIL"
    fi
fi

mkdir -p "$OUT_DIR"

# Build subject string
SUBJ="/CN=${CN}"
if [ -n "$EMAIL" ]; then
    SUBJ="${SUBJ}/emailAddress=${EMAIL}"
fi
if [ -n "$ORG" ]; then
    SUBJ="${SUBJ}/O=${ORG}"
fi
if [ -n "$COUNTRY" ]; then
    SUBJ="${SUBJ}/C=${COUNTRY}"
fi
if [ -n "$STATE" ]; then
    SUBJ="${SUBJ}/ST=${STATE}"
fi

echo "Generating X.509 certificate (mode: ${MODE})..."
echo "  Subject: ${SUBJ}"
echo "  WebID SAN: ${WEBID}"
echo "  Requested duration: ${VALIDITY_DAYS} (plain number = days; months:N = calendar months)"

CA_CERT_URL=""

case "$MODE" in
    self-signed|direct-self-signed|local-ca)
        YOUID_P12_PASSWORD="$PASSWORD" python3 "$SCRIPT_DIR/certificate_backend.py" \
            --mode "$MODE" --common-name "$CN" --webid "$WEBID" \
            --email "$EMAIL" --org "$ORG" --country "$COUNTRY" --state "$STATE" \
            --key-type "$KEY_TYPE" --days "$VALIDITY_DAYS" --output-dir "$OUT_DIR" \
            --ca-p12 "$CA_P12" --ca-password-file "$CA_PASSWORD_FILE" --ca-url "$CA_URL"
        ISSUER=$("$OPENSSL_BIN" x509 -in "$OUT_DIR/cert.pem" -issuer -noout | sed 's/issuer=//')
        if [ -f "$OUT_DIR/ca.pem" ]; then CA_CERT_URL="ca.pem"; fi
        ;;

    letsencrypt|zerossl)
        # ---- CA-signed certificate via ACME ----
        echo "  Mode: ${MODE}"

        acme_server=""
        acme_server=$(get_acme_server "$MODE" "$ACME_STAGING")

        if [ "$ACME_STAGING" = "1" ]; then
            echo "  Using LET'S ENCRYPT STAGING server (test certificates)"
        fi

        # Ensure acme.sh is installed
        ensure_acme_sh "$ACME_EMAIL"

        # Generate RSA key and CSR with DNS + URI SANs
        generate_csr \
            "${OUT_DIR}/key.pem" \
            "${OUT_DIR}/csr.pem" \
            "$SUBJ" \
            "$ACME_DOMAIN" \
            "$WEBID"

        # Handle ZeroSSL EAB
        eab_kid=""
        eab_hmac=""
        if [ "$MODE" = "zerossl" ] && [ -n "$ZEROSSL_API_KEY" ]; then
            eab_response=""
            eab_response=$(zerossl_fetch_eab "$ZEROSSL_API_KEY")
            eab_kid=$(echo "$eab_response" | cut -d: -f1)
            eab_hmac=$(echo "$eab_response" | cut -d: -f2-)
            echo "  ZeroSSL EAB credentials obtained"
        fi

        # Sign CSR via ACME
        run_acme_sign "$ACME_DOMAIN" "${OUT_DIR}/csr.pem" \
            "$eab_kid" "$eab_hmac" "$acme_server"

        # Download signed certificates
        download_signed_cert "$ACME_DOMAIN" "$OUT_DIR"

        # Clean up acme.sh domain data
        acme_cleanup "$ACME_DOMAIN"

        # Remove CSR (intermediate artifact)
        rm -f "${OUT_DIR}/csr.pem"

        # Extract issuer from CA-signed cert
        ISSUER=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -issuer -noout | sed 's/issuer=//' | sed 's/^ *//')

        # Set CA cert URL based on issuer
        if echo "$ISSUER" | grep -qi "Let's Encrypt"; then
            CA_CERT_URL="https://letsencrypt.org/certs/2024/"
        elif echo "$ISSUER" | grep -qi "ZeroSSL"; then
            CA_CERT_URL="https://zerossl.com/resources/"
        fi

        # NOTE: key.pem is kept (not deleted) for PKCS#12 generation below
        ;;

    *)
        echo "Error: unknown mode '$MODE'. Use: self-signed, letsencrypt, or zerossl"
        exit 1
        ;;
esac

# ---- Post-generation: DER, PKCS#12, and cert data extraction ----
# (shared by all modes)

# Export DER format
"$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -outform DER -out "${OUT_DIR}/cert.crt"

# Export PKCS#12 (key.pem exists for self-signed; kept for ACME modes)
if { [ "$MODE" = "letsencrypt" ] || [ "$MODE" = "zerossl" ]; } && [ -f "${OUT_DIR}/key.pem" ]; then
    "$OPENSSL_BIN" pkcs12 -export \
        -in "${OUT_DIR}/cert.pem" \
        -inkey "${OUT_DIR}/key.pem" \
        -out "${OUT_DIR}/cert.p12" \
        -passout "pass:${PASSWORD}" \
        -name "${CN}"
    # Clean up private key after PKCS#12 bundle
    rm -f "${OUT_DIR}/key.pem"
fi

echo "Extracting certificate data..."

# Extract fingerprints
FINGERPRINT_HEX=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -fingerprint -sha1 -noout | cut -d= -f2 | tr '[:upper:]' '[:upper:]')
FINGERPRINT_256_HEX=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -fingerprint -sha256 -noout | cut -d= -f2 | tr '[:upper:]' '[:upper:]')
FINGERPRINT_COLON="$FINGERPRINT_HEX"

# Fingerprint without colons
FP_NOCOLON=$(echo "$FINGERPRINT_HEX" | tr -d ':')
FP_256_NOCOLON=$(echo "$FINGERPRINT_256_HEX" | tr -d ':')

# Compute NI URI (base64url-encoded SHA-256 of DER)
DER_SHA256_B64=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -outform DER | "$OPENSSL_BIN" dgst -sha256 -binary | base64 | tr '+/' '-_' | tr -d '=')
NI_URI="ni:///sha-256;${DER_SHA256_B64}"

# Compute DI URI
DI_URI="urn:di:sha-256;${FP_256_NOCOLON}"

# vCard digest URI
VCARD_DIGEST_URI="data:text/plain;sha-256;${FP_256_NOCOLON}"

# Modulus (hex)
# (RSA only — an Ed25519 cert has no modulus/exponent; publish its key as a JWK instead)
if [ "$KEY_TYPE" = "rsa" ]; then
    MODULUS=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -modulus -noout | sed 's/Modulus=//')
else
    MODULUS=""
fi

# Exponent (extract from cert, default 65537 for RSA)
if [ "$KEY_TYPE" = "rsa" ]; then
    EXPONENT=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -text -noout | awk '/Exponent:/ {print $2}' || echo "65537")
else
    EXPONENT=""
fi

# Serial number
SERIAL=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -serial -noout | cut -d= -f2 | tr '[:upper:]' '[:upper:]')

# Dates (ISO 8601)
NOT_BEFORE=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -dates -noout | grep notBefore | cut -d= -f2)
NOT_AFTER=$("$OPENSSL_BIN" x509 -in "${OUT_DIR}/cert.pem" -dates -noout | grep notAfter | cut -d= -f2)

# Convert dates to ISO 8601
if [[ "$OSTYPE" == "darwin"* ]]; then
    DATE_BEFORE=$(date -u -j -f "%b %d %T %Y %Z" "${NOT_BEFORE}" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "${NOT_BEFORE}")
    DATE_AFTER=$(date -u -j -f "%b %d %T %Y %Z" "${NOT_AFTER}" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "${NOT_AFTER}")
else
    DATE_BEFORE=$(date -u -d "${NOT_BEFORE}" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "${NOT_BEFORE}")
    DATE_AFTER=$(date -u -d "${NOT_AFTER}" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "${NOT_AFTER}")
fi

# Email hash
if [ -n "$EMAIL" ]; then
    PDP_MAIL_SHA1=$(printf "%s" "$EMAIL" | "$OPENSSL_BIN" dgst -sha1 | cut -d' ' -f2)
else
    PDP_MAIL_SHA1=""
fi

export YOUID_META_subj_name="${CN}"
export YOUID_META_subj_email="${EMAIL}"
export YOUID_META_subj_org="${ORG}"
export YOUID_META_subj_country="${COUNTRY}"
export YOUID_META_subj_state="${STATE}"
export YOUID_META_webid="${WEBID}"
export YOUID_META_modulus="${MODULUS}"
export YOUID_META_exponent="${EXPONENT}"
export YOUID_META_serial="${SERIAL}"
export YOUID_META_subject="${SUBJ}"
export YOUID_META_issuer="${ISSUER}"
export YOUID_META_date_before="${DATE_BEFORE}"
export YOUID_META_date_after="${DATE_AFTER}"
export YOUID_META_fingerprint_hex="${FINGERPRINT_HEX}"
export YOUID_META_fingerprint_256_hex="${FINGERPRINT_256_HEX}"
export YOUID_META_fingerprint_ni="${NI_URI}"
export YOUID_META_fingerprint_di="${DI_URI}"
export YOUID_META_fingerprint_colon="${FINGERPRINT_COLON}"
export YOUID_META_vcard_digest_uri="${VCARD_DIGEST_URI}"
export YOUID_META_pdp_mail_sha1="${PDP_MAIL_SHA1}"
export YOUID_META_ca_cert_url="${CA_CERT_URL}"
export YOUID_META_cert_type="${MODE}"
export YOUID_META_key_type="${KEY_TYPE}"
PYTHONPATH="$SCRIPT_DIR${PYTHONPATH:+:$PYTHONPATH}" python3 - "$OUT_DIR/cert_data.json" <<'PYMETA'
import os, json, sys, html
data = {k.removeprefix('YOUID_META_'): v for k, v in os.environ.items() if k.startswith('YOUID_META_')}
from pathlib import Path
from cryptography import x509
from public_key import describe
cert = x509.load_pem_x509_certificate(Path(sys.argv[1]).with_name('cert.pem').read_bytes())
actual = describe(cert.public_key())
if actual['key_type'] != data['key_type']:
    raise ValueError('Issued certificate algorithm differs from requested algorithm')
data.update(actual)
data['signature_algorithm'] = cert.signature_algorithm_oid._name
email = data['subj_email']
data['subj_email_mailto'] = 'mailto:' + email
data['subj_email_mailto_href'] = '<a href="mailto:' + html.escape(email, quote=True) + '">' + html.escape(email) + '</a>'
with open(sys.argv[1], 'w') as f:
    json.dump(data, f, indent=2)
PYMETA

echo ""
echo "=== Certificate Generated Successfully ==="
echo "  Mode:    ${MODE}"
echo "  cert.pem:  ${OUT_DIR}/cert.pem"
echo "  cert.crt:  ${OUT_DIR}/cert.crt"
echo "  cert.p12:  ${OUT_DIR}/cert.p12 (password-protected)"
echo "  cert_data: ${OUT_DIR}/cert_data.json"
if [ "$MODE" != "self-signed" ] && [ -f "${OUT_DIR}/ca.cer" ]; then
    echo "  ca.cer:    ${OUT_DIR}/ca.cer"
fi
echo ""
echo "Fingerprint (SHA-1):   ${FINGERPRINT_HEX}"
echo "Fingerprint (SHA-256): ${FINGERPRINT_256_HEX}"
echo "NI URI:               ${NI_URI}"
echo "DI URI:               ${DI_URI}"
if [ -f "$OUT_DIR/ca.p12" ]; then echo "  ca.p12:    $OUT_DIR/ca.p12 (password-protected CA private bundle)"; fi
if [ -n "$CA_CERT_URL" ]; then
    echo "CA Cert URL:          ${CA_CERT_URL}"
fi
