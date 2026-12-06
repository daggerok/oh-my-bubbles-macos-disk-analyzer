#!/bin/sh
# Copies the built app to ~/Applications and links the oh-my-bubbles launcher into ~/.local/bin (PREFIX overrides)
set -eu
cd "$(dirname "$0")/.."

APP="dist/Oh my Bubbles.app"
[ -d "$APP" ] || { echo "install.sh: $APP is missing, run make app first" >&2; exit 1; }
BIN_DIR="${PREFIX:-$HOME/.local/bin}"

mkdir -p "$HOME/Applications" "$BIN_DIR"
rm -rf "$HOME/Applications/Oh my Bubbles.app"
cp -R "$APP" "$HOME/Applications/"
# the command was `ohmybubbles` until 1.3.3: only the new name stays
rm -f "$BIN_DIR/ohmybubbles"
ln -sf "$(pwd)/scripts/oh-my-bubbles" "$BIN_DIR/oh-my-bubbles"
echo "installed ~/Applications/Oh my Bubbles.app and $BIN_DIR/oh-my-bubbles"
# the bundle id the app had on its first day: its Full Disk Access entry is dead, System Settings should not list it
tccutil reset SystemPolicyAllFiles "io.github.daggerok.ohmybubble" >/dev/null 2>&1 || true
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "add $BIN_DIR to PATH to type oh-my-bubbles from anywhere: echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.zshrc" ;;
esac
