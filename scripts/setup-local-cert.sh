#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${1:-Tadar Local}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Check if a code-signing identity with this name already exists.
if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$CERT_NAME\""; then
  echo "Code signing identity '$CERT_NAME' already exists."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

P12_PASS="$(openssl rand -hex 16)"

cat > "$TMP_DIR/cert.cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_ext
prompt = no

[dn]
CN = $CERT_NAME

[v3_ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cfg" >/dev/null 2>&1

# Export PKCS#12 using legacy compatibility flags supported by macOS `security import`.
if ! openssl pkcs12 -export -legacy \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/identity.p12" \
  -name "$CERT_NAME" \
  -passout "pass:$P12_PASS" >/dev/null 2>&1; then
  openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/identity.p12" \
    -name "$CERT_NAME" \
    -passout "pass:$P12_PASS" >/dev/null 2>&1
fi

security import "$TMP_DIR/identity.p12" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -f pkcs12 \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null

echo "Created local code signing identity: '$CERT_NAME' (10-year validity in login.keychain-db)."
echo "Note: To mark it trusted for codesign --verify -v, open Keychain Access -> '$CERT_NAME' -> Trust -> Code Signing: Always Trust."
