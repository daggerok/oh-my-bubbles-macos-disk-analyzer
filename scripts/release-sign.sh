#!/bin/sh
# Signs the built app with the release certificate: usage release-sign.sh [app], default dist/Oh my Bubbles.app
# The certificate comes from the environment (GitHub Actions secrets): RELEASE_CERT_P12 (base64 of the p12) and
# RELEASE_CERT_PASSWORD. Without them the app keeps its ad-hoc signature and the script says so and ends well.
# It puts a keychain of its own into the search list for the time of the signing, so it runs only on a CI machine
# (CI=true); on your own Mac `make run` signs with your identity instead
set -eu
FROM="$(pwd)"
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
case "${1:-}" in
  "") APP="$ROOT/dist/Oh my Bubbles.app" ;;
  /*) APP="$1" ;;
  *) APP="$FROM/$1" ;;
esac
[ -d "$APP" ] || { echo "release-sign.sh: $APP is missing, run make app first" >&2; exit 1; }

if [ -z "${RELEASE_CERT_P12:-}" ] || [ -z "${RELEASE_CERT_PASSWORD:-}" ]; then
  echo "release-sign.sh: no RELEASE_CERT_P12 and RELEASE_CERT_PASSWORD secrets: the app stays ad-hoc signed. It runs, but Full Disk Access is asked again after every update. See README, Releases"
  exit 0
fi
[ "${CI:-}" = "true" ] || { echo "release-sign.sh: only for a CI machine (it changes the keychain search list)" >&2; exit 1; }

WORK="${RUNNER_TEMP:-$ROOT/.build}/release-sign"
KEYCHAIN="$WORK/release.keychain-db"
mkdir -p "$WORK"
BEFORE="$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')"
cleanup() {
  echo "$BEFORE" | tr '\n' '\0' | xargs -0 security list-keychains -d user -s
  security delete-keychain "$KEYCHAIN" 2>/dev/null || true
  rm -f "$WORK/cert.p12"
}
trap cleanup EXIT

KEY="$(openssl rand -hex 24)"
echo "$RELEASE_CERT_P12" | base64 --decode > "$WORK/cert.p12"
security delete-keychain "$KEYCHAIN" 2>/dev/null || true
security create-keychain -p "$KEY" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security unlock-keychain -p "$KEY" "$KEYCHAIN"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$RELEASE_CERT_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEY" "$KEYCHAIN" >/dev/null
{ echo "$BEFORE"; echo "$KEYCHAIN"; } | tr '\n' '\0' | xargs -0 security list-keychains -d user -s

# by its hash: a self-signed certificate has no trust chain, so it is not among the "valid" identities by name
IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/^ *1\)/ {print $2; exit}')"
[ -n "$IDENTITY" ] || { echo "release-sign.sh: the p12 holds no code signing identity" >&2; exit 1; }
codesign --force --keychain "$KEYCHAIN" --sign "$IDENTITY" --identifier io.github.daggerok.ohmybubbles "$APP"
codesign --verify --deep --strict "$APP"
echo "signed $APP"
codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => /requirement: /p'
