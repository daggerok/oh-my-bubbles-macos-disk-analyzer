#!/bin/sh
# UI smoke check: the app scans a small made-up folder, draws one frame and reports the level as JSON.
# Everything stays inside .build of this repo. Skips itself on a machine without a window session or a Metal device
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/OhMyBubbles"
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

# the whole removal path on the made-up folder with a made-up Trash folder: remove the biggest item, put it back
"$BIN" --root "$WORK/fixture" --trash-root "$WORK/trash" --demo remove > "$WORK/removal.json" 2> "$WORK/errors.log" &
PID=$!
WAITED=0
while kill -0 "$PID" 2>/dev/null; do
  sleep 1
  WAITED=$((WAITED + 1))
  if [ "$WAITED" -ge 60 ]; then kill "$PID" 2>/dev/null || true; fail "the removal check did not report in 60 s"; fi
done
REPORT="$(cat "$WORK/removal.json")"
echo "$REPORT"
case "$REPORT" in *'"removed":"big"'*) ;; *) fail "the biggest item was not the one removed" ;; esac
case "$REPORT" in *'"afterRemove":{"failures":[],"names":["medium","top.bin","small"]'*'"total":147'*) ;; *) fail "after the removal the level is not medium, top.bin, small" ;; esac
case "$REPORT" in *'"inTrash":true'*) ;; *) fail "the item is not under its full original path in the Trash folder" ;; esac
case "$REPORT" in *'"afterUndo":{"failures":[],"names":["big","medium","top.bin","small"]'*'"total":399'*) ;; *) fail "undo did not bring the item back" ;; esac
[ -f "$WORK/fixture/big/movie.mp4" ] || fail "the file is not back on disk"
[ ! -e "$WORK/trash$WORK/fixture/big" ] || fail "the Trash folder still holds the item"

# a selection across folders: medium without medium/deeper, plus top.bin; removed together, then put back
"$BIN" --root "$WORK/fixture" --trash-root "$WORK/trash" --demo select-remove > "$WORK/selection.json" 2> "$WORK/errors.log" &
PID=$!
WAITED=0
while kill -0 "$PID" 2>/dev/null; do
  sleep 1
  WAITED=$((WAITED + 1))
  if [ "$WAITED" -ge 60 ]; then kill "$PID" 2>/dev/null || true; fail "the selection check did not report in 60 s"; fi
done
REPORT="$(cat "$WORK/selection.json")"
echo "$REPORT"
case "$REPORT" in *'"partial":true,"picks":2,"selected":10485760,"selectionLeft":0,"willFree":10485760'*) ;; *) fail "the selection is not 2 picks of 10 MB with a partly selected folder" ;; esac
case "$REPORT" in *'"afterRemove":{"failures":[],"names":["big","medium","small"],"total":29425664}'*) ;; *) fail "after removing the selection the level is not big, medium, small" ;; esac
case "$REPORT" in *'"keptOnDisk":true'*) ;; *) fail "the excluded folder was removed" ;; esac
case "$REPORT" in *'"afterUndo":{"failures":[],"names":["big","medium","top.bin","small"],"total":39911424}'*) ;; *) fail "undo did not bring the selection back" ;; esac
[ -f "$WORK/fixture/medium/deeper/photo.jpg" ] && [ -f "$WORK/fixture/medium/archive.zip" ] || fail "files are missing after the undo"

# `oh-my-bubbles <path>`: the launcher makes the path absolute, the app starts with one bubble of the folder or the
# file, and a wrong path gives the whole disk with a notice
start_report() {
  "$BIN" "$@" --report-start > "$WORK/start.json" 2>> "$WORK/errors.log" &
  PID=$!
  WAITED=0
  while kill -0 "$PID" 2>/dev/null; do
    sleep 1
    WAITED=$((WAITED + 1))
    if [ "$WAITED" -ge 30 ]; then kill "$PID" 2>/dev/null || true; fail "no first picture in 30 s for: $*"; fi
  done
  cat "$WORK/start.json"
}
ln -s "$WORK/fixture/medium" "$WORK/link"
ASKED="$(cd "$WORK" && OH_MY_BUBBLES_PRINT=1 sh "$ROOT/scripts/oh-my-bubbles" --dry-run fixture/medium)"
[ "$ASKED" = "--dry-run
--open=$WORK/fixture/medium" ] || fail "the launcher did not make the path absolute: $ASKED"
ASKED="$(cd / && OH_MY_BUBBLES_PRINT=1 sh "$ROOT/scripts/oh-my-bubbles" Users)"
[ "$ASKED" = "--open=/Users" ] || fail "the launcher from / gave: $ASKED"
REPORT="$(start_report --dry-run "--open=$WORK/fixture/medium")"
case "$REPORT" in *'"bubbles":1,"folder":true,"location":"first bubble","name":"medium","notice":""'*'"wholeDisk":false'*) ;; *) fail "a folder did not start as one bubble: $REPORT" ;; esac
REPORT="$(start_report "--open=$WORK/fixture/top.bin")"
case "$REPORT" in *'"bubbles":1,"folder":false,"location":"first bubble","name":"top.bin","notice":""'*) ;; *) fail "a file did not start as one bubble: $REPORT" ;; esac
REPORT="$(start_report "--open=$WORK/link")"
case "$REPORT" in *'"folder":true,"location":"first bubble","name":"medium"'*) ;; *) fail "a link did not show the folder it points to: $REPORT" ;; esac
REPORT="$(start_report "--open=$WORK/nothing-here")"
case "$REPORT" in *'"name":"'*'","notice":"'*'nothing-here'*'is not a folder or a file, showing the whole disk"'*'"wholeDisk":true'*) ;; *) fail "a wrong path did not give the disk and a notice: $REPORT" ;; esac

rm -rf "$WORK"
echo "smoke: ok"
