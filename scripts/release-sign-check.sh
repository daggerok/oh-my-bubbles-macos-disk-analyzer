#!/bin/sh
# CI check of the release signing: a throwaway certificate, two different builds of the app signed with it, and
# their designated requirement must be the same text (that is what macOS ties Full Disk Access to).
# Only on a CI machine, see release-sign.sh
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
[ "${CI:-}" = "true" ] || { echo "release-sign-check: skipped, only for a CI machine"; exit 0; }
APP="$ROOT/dist/Oh my Bubbles.app"
[ -d "$APP" ] || { echo "release-sign-check: $APP is missing, run make app first" >&2; exit 1; }

WORK="$ROOT/.build/release-sign-check"
mkdir -p "$WORK/one" "$WORK/two"
OUT="$WORK/cert" "$ROOT/scripts/make-release-cert.sh" >/dev/null
RELEASE_CERT_P12="$(base64 -i "$WORK/cert/release-cert.p12")"
RELEASE_CERT_PASSWORD="$(cat "$WORK/cert/release-cert.password")"
export RELEASE_CERT_P12 RELEASE_CERT_PASSWORD

cp -R "$APP" "$WORK/one/"
cp -R "$APP" "$WORK/two/"
# the second one is another build: a newer version and a changed file inside
plutil -replace CFBundleShortVersionString -string "99.0.0" "$WORK/two/Oh my Bubbles.app/Contents/Info.plist"
echo "# next build" >> "$WORK/two/Oh my Bubbles.app/Contents/Resources/oh-my-bubbles"
ONE="$("$ROOT/scripts/release-sign.sh" "$WORK/one/Oh my Bubbles.app" | sed -n 's/^requirement: //p')"
TWO="$("$ROOT/scripts/release-sign.sh" "$WORK/two/Oh my Bubbles.app" | sed -n 's/^requirement: //p')"
echo "release-sign-check: first build:  $ONE"
echo "release-sign-check: second build: $TWO"
[ -n "$ONE" ] || { echo "release-sign-check: no requirement was read" >&2; exit 1; }
[ "$ONE" = "$TWO" ] || { echo "release-sign-check: the requirement changed between two builds" >&2; exit 1; }
case "$ONE" in
  *cdhash*) echo "release-sign-check: the requirement is tied to one build (cdhash), not to the certificate" >&2; exit 1 ;;
esac
echo "release-sign-check: ok"
