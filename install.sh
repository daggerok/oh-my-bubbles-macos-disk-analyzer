#!/bin/sh
# Oh my Bubbles in one command, no Xcode needed:
#   curl -fsSL https://raw.githubusercontent.com/daggerok/oh-my-bubbles-macos-disk-analyzer/main/install.sh | sh
# Downloads the latest release, puts the app into ~/Applications and the `oh-my-bubbles` command into ~/.local/bin.
# Run it again to update. Remove everything it installed: the same command ending with `| sh -s -- --uninstall`
# For checks: OH_MY_BUBBLES_ZIP (an URL or a file), OH_MY_BUBBLES_APP_DIR, OH_MY_BUBBLES_BIN_DIR
set -eu

REPO="daggerok/oh-my-bubbles-macos-disk-analyzer"
NAME="Oh my Bubbles.app"
# the certificate every release is signed with (README, "The release certificate"): a public fingerprint. An app
# signed by anything else, ad-hoc included, is not installed
REQUIREMENT='identifier "io.github.daggerok.ohmybubbles" and certificate leaf = H"985bcedb1684c5fcfd9e663dc273450c7f6ffcd8"'

fail() {
  echo "install.sh: $1" >&2
  exit 1
}

# only the copy this script replaces: another copy of the app (a developer build elsewhere) may stay open
stop_if_running() {
  if pgrep -f "$INSTALLED/Contents/MacOS/OhMyBubbles" >/dev/null 2>&1; then
    fail "Oh my Bubbles is open: quit it (Cmd-Q) and run this again"
  fi
}

# everything runs from here, so a download that broke off halfway runs nothing
main() {
  APP_DIR="${OH_MY_BUBBLES_APP_DIR:-$HOME/Applications}"
  BIN_DIR="${OH_MY_BUBBLES_BIN_DIR:-$HOME/.local/bin}"
  ZIP="${OH_MY_BUBBLES_ZIP:-https://github.com/$REPO/releases/latest/download/OhMyBubbles.zip}"
  INSTALLED="${APP_DIR:?}/${NAME:?}"

  [ "$(uname -s)" = "Darwin" ] || fail "Oh my Bubbles is a Mac app, this is $(uname -s)"

  if [ "${1:-}" = "--uninstall" ]; then
    stop_if_running
    rm -rf "${INSTALLED:?}"
    rm -f "${BIN_DIR:?}/oh-my-bubbles" "${BIN_DIR:?}/ohmybubbles"
    echo "removed $INSTALLED and the oh-my-bubbles command"
    echo "your settings, the saved picture of the disk and the removal log stay. To remove them too:"
    echo "  defaults delete io.github.daggerok.ohmybubbles"
    echo "  rm -rf ~/Library/Caches/io.github.daggerok.ohmybubbles"
    echo "  rm -rf ~/Library/Application\\ Support/io.github.daggerok.ohmybubbles"
    echo "  tccutil reset SystemPolicyAllFiles io.github.daggerok.ohmybubbles"
    exit 0
  fi

  MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
  [ "$MAJOR" -ge 26 ] || fail "Oh my Bubbles needs macOS 26 or newer, this Mac has $(sw_vers -productVersion)"
  stop_if_running

  WORK="$(mktemp -d "${TMPDIR:-/tmp}/oh-my-bubbles.XXXXXX")"
  trap 'rm -rf "${WORK:?}"' EXIT
  case "$ZIP" in
    http://* | https://*)
      echo "downloading $ZIP"
      curl -fsSL "$ZIP" -o "$WORK/app.zip" ||
        fail "could not download the app. If no release is published yet, build it from the source: https://github.com/$REPO#for-developers"
      ;;
    *) cp "$ZIP" "$WORK/app.zip" ;;
  esac
  ditto -x -k "$WORK/app.zip" "$WORK/unpacked"
  [ -d "$WORK/unpacked/$NAME" ] || fail "the download does not hold $NAME"
  ID="$(plutil -extract CFBundleIdentifier raw "$WORK/unpacked/$NAME/Contents/Info.plist")"
  [ "$ID" = "io.github.daggerok.ohmybubbles" ] || fail "the download is another app ($ID)"
  codesign --verify --deep --strict "$WORK/unpacked/$NAME" || fail "the signature of the download is broken, nothing was installed"
  codesign --verify -R="$REQUIREMENT" "$WORK/unpacked/$NAME" ||
    fail "the download is not signed with the release certificate of Oh my Bubbles, nothing was installed"

  mkdir -p "$APP_DIR" "$BIN_DIR"
  rm -rf "${INSTALLED:?}"
  mv "$WORK/unpacked/$NAME" "$INSTALLED"
  # the command was `ohmybubbles` until 1.3.3
  rm -f "${BIN_DIR:?}/ohmybubbles"
  ln -sf "$INSTALLED/Contents/Resources/oh-my-bubbles" "$BIN_DIR/oh-my-bubbles"

  VERSION="$(plutil -extract CFBundleShortVersionString raw "$INSTALLED/Contents/Info.plist")"
  echo "installed Oh my Bubbles $VERSION: $INSTALLED"
  echo "start it: type oh-my-bubbles, or open \"Oh my Bubbles\" from Spotlight"
  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "to type oh-my-bubbles from anywhere add $BIN_DIR to PATH: echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.zshrc" ;;
  esac
}

main "$@"
