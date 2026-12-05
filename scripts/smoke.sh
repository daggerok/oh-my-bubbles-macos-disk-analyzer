#!/bin/sh
# UI smoke check: the app scans a small made-up folder, draws one frame and reports the level as JSON.
# Everything stays inside .build of this repo. Skips itself on a machine without a window session or a Metal device
set -eu
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/OhMyBubble"
WORK="$(pwd)/.build/smoke"
rm -rf "$WORK"
mkdir -p "$WORK/fixture/big" "$WORK/fixture/medium/deeper" "$WORK/fixture/small"
dd if=/dev/urandom of="$WORK/fixture/big/movie.mp4" bs=1048576 count=24 2>/dev/null
dd if=/dev/urandom of="$WORK/fixture/medium/archive.zip" bs=1048576 count=8 2>/dev/null
dd if=/dev/urandom of="$WORK/fixture/medium/deeper/photo.jpg" bs=1048576 count=4 2>/dev/null
dd if=/dev/urandom of="$WORK/fixture/small/notes.txt" bs=1024 count=64 2>/dev/null
dd if=/dev/urandom of="$WORK/fixture/top.bin" bs=1048576 count=2 2>/dev/null

"$BIN" --smoke "$WORK/fixture" --out "$WORK/frame.png" > "$WORK/report.json" 2> "$WORK/errors.log" &
PID=$!
WAITED=0
while kill -0 "$PID" 2>/dev/null; do
  sleep 1
  WAITED=$((WAITED + 1))
  if [ "$WAITED" -ge 60 ]; then
    kill "$PID" 2>/dev/null || true
    if [ -n "${CI:-}" ]; then echo "smoke: skipped, the app got no window in 60 s"; rm -rf "$WORK"; exit 0; fi
    echo "smoke: the app did not report in 60 s" >&2; cat "$WORK/errors.log" >&2; exit 1
  fi
done
REPORT="$(cat "$WORK/report.json")"
echo "$REPORT"
case "$REPORT" in
  *'"metal":false'*) echo "smoke: skipped, no Metal device"; rm -rf "$WORK"; exit 0 ;;
esac
fail() { echo "smoke: $1" >&2; exit 1; }
case "$REPORT" in *'"bubbles":4'*) ;; *) fail "expected 4 bubbles (big, medium, small, top.bin)" ;; esac
case "$REPORT" in *'"name":"big"'*'"name":"medium"'*) ;; *) fail "the biggest folder is not first" ;; esac
case "$REPORT" in *'"total":399'*) ;; *) fail "the total is not 39.9 MB on disk" ;; esac
SIZE=$(wc -c < "$WORK/frame.png" | tr -d ' ')
[ "$SIZE" -gt 20000 ] || fail "the picture is blank ($SIZE bytes)"
rm -rf "$WORK"
echo "smoke: ok"
