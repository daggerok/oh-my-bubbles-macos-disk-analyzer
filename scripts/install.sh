#!/bin/sh
# Copies the built app to ~/Applications and links the ohmybubbles launcher into ~/.local/bin (PREFIX overrides)
set -eu
cd "$(dirname "$0")/.."

APP="dist/Oh my Bubbles.app"
[ -d "$APP" ] || { echo "install.sh: $APP is missing, run make app first" >&2; exit 1; }
BIN_DIR="${PREFIX:-$HOME/.local/bin}"

mkdir -p "$HOME/Applications" "$BIN_DIR"
# the app was called "Oh my Bubble" until 2026-12-04: its old copy and the old launcher link go, exactly these two paths
rm -rf "$HOME/Applications/Oh my Bubble.app"
if [ -L "$HOME/.local/bin/ohmybubble" ]; then rm -f "$HOME/.local/bin/ohmybubble"; fi
rm -rf "$HOME/Applications/Oh my Bubbles.app"
cp -R "$APP" "$HOME/Applications/"
ln -sf "$(pwd)/scripts/ohmybubbles" "$BIN_DIR/ohmybubbles"
echo "installed ~/Applications/Oh my Bubbles.app and $BIN_DIR/ohmybubbles"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "add $BIN_DIR to PATH to type ohmybubbles from anywhere: echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.zshrc" ;;
esac
