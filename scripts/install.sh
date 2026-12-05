#!/bin/sh
# Copies the built app to ~/Applications and links the ohmybubble launcher into ~/.local/bin (PREFIX overrides)
set -eu
cd "$(dirname "$0")/.."

APP="dist/Oh my Bubble.app"
[ -d "$APP" ] || { echo "install.sh: $APP is missing, run make app first" >&2; exit 1; }
BIN_DIR="${PREFIX:-$HOME/.local/bin}"

mkdir -p "$HOME/Applications" "$BIN_DIR"
rm -rf "$HOME/Applications/Oh my Bubble.app"
cp -R "$APP" "$HOME/Applications/"
ln -sf "$(pwd)/scripts/ohmybubble" "$BIN_DIR/ohmybubble"
echo "installed ~/Applications/Oh my Bubble.app and $BIN_DIR/ohmybubble"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "add $BIN_DIR to PATH to type ohmybubble from anywhere: echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.zshrc" ;;
esac
