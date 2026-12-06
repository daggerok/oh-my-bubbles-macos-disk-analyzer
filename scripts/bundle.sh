#!/bin/sh
# Release build -> dist/Oh my Bubbles.app -> signed with the local Apple Development identity.
# A stable identity keeps the Full Disk Access grant across rebuilds; an ad-hoc signature (CI, or no identity) does not
set -eu
cd "$(dirname "$0")/.."

APP="dist/Oh my Bubbles.app"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/OhMyBubbles"

rm -rf "dist/Oh my Bubbles.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OhMyBubbles"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# the launcher travels inside the app, so the one-command install can link it without the source
cp scripts/oh-my-bubbles "$APP/Contents/Resources/oh-my-bubbles"
find Resources -mindepth 1 -maxdepth 1 ! -name Info.plist -exec cp -R {} "$APP/Contents/Resources/" \;

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="-"
  echo "bundle.sh: no Apple Development identity, signing ad-hoc: Full Disk Access will not survive a rebuild" >&2
fi
codesign --force --sign "$IDENTITY" --identifier io.github.daggerok.ohmybubbles "$APP" 2>&1 | grep -v "replacing existing signature" || true
echo "built $APP"
# the certificate name holds the owner's name and email: masked, so it never lands in a log or an issue
codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => /requirement: /p' | sed -E 's/(subject\.CN\] = )"[^"]*"/\1"<identity>"/'
