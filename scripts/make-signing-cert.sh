#!/bin/zsh
# Creates the "StepGuide Local Signing" certificate in this Mac's login keychain, so
# scripts/build-app.sh can sign builds the same way each time and macOS keeps StepGuide's
# Screen Recording permission across rebuilds. Run once per Mac. The private key is made
# here and stays in the keychain; nothing is written to the repository.
set -euo pipefail
NAME="StepGuide Local Signing"

if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "\"$NAME\" is already in the keychain. Nothing to do."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

# macOS's own openssl (LibreSSL) writes a .p12 that the keychain can import.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
PW="$(/usr/bin/openssl rand -hex 16)"   # Only protects the temporary .p12 file.
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -out "$TMP/id.p12" -passout "pass:$PW"
security import "$TMP/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PW" -T /usr/bin/codesign

echo "Created \"$NAME\". Build with scripts/build-app.sh, then allow StepGuide once in"
echo "System Settings ▸ Privacy & Security ▸ Screen & System Audio Recording."
