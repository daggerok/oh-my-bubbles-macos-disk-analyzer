#!/bin/sh
# Makes the self-signed certificate the Release workflow signs with, once. The same certificate for every release
# keeps the app's designated requirement the same, so macOS keeps Full Disk Access after an update.
# Writes release-cert.p12 and release-cert.password into OUT (default .build/release-cert, gitignored) and prints the
# two commands that store them as GitHub Actions secrets. Nothing here is committed, nothing is printed but paths
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="${OUT:-$ROOT/.build/release-cert}"
NAME="${CERT_NAME:-Oh my Bubbles Release}"

[ -e "$OUT/release-cert.p12" ] && { echo "make-release-cert.sh: $OUT/release-cert.p12 is already there: a new certificate would make every user grant Full Disk Access again. Remove the folder first if you mean it" >&2; exit 1; }
mkdir -p "$OUT"
chmod 700 "$OUT"
umask 077

cat > "$OUT/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

openssl rand -hex 24 > "$OUT/release-cert.password"
# 20 years: when it runs out, a new certificate means one more Full Disk Access question for everybody
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$OUT/openssl.cnf" \
  -keyout "$OUT/key.pem" -out "$OUT/cert.pem" 2>/dev/null
# the old algorithms on purpose: the `security` tool of macOS cannot read the defaults of OpenSSL 3
openssl pkcs12 -export -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -inkey "$OUT/key.pem" -in "$OUT/cert.pem" -name "$NAME" \
  -out "$OUT/release-cert.p12" -passout "file:$OUT/release-cert.password" 2>/dev/null
rm -f "$OUT/key.pem" "$OUT/openssl.cnf"

echo "made $OUT/release-cert.p12"
echo "store both as secrets of the repo (run from the repo folder):"
echo "  base64 -i \"$OUT/release-cert.p12\" | gh secret set RELEASE_CERT_P12"
echo "  gh secret set RELEASE_CERT_PASSWORD < \"$OUT/release-cert.password\""
echo "then keep a copy of the folder somewhere safe outside the repo (a password manager) and remove it here:"
echo "  rm -r \"$OUT\""
