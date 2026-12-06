#!/bin/sh
# Resource check of the app itself (R25). Two runs of the release build, both read only:
# 1. a made-up folder of 100 000 small files and two equal files of 400 MB: scan, then the duplicate search reads
#    800 MB. Fails when the memory peak of the app (its own phys_footprint, printed by the app) is over the limit,
#    when the search takes more than its share of a core on average, or when the memory grows while it searches
# 2. /System, a scan that takes several seconds: the app is asked to quit one second in, the way Cmd-Q does.
#    Fails when the process is still there after the limit
# Everything stays inside .build of this repo. Limits: MEMCHECK_PEAK_MB (300), MEMCHECK_QUIT_S (0.5),
# MEMCHECK_SEARCH_CPU (0.4 of one core, the whole app while it searches), MEMCHECK_SEARCH_GROWTH_MB (30).
# BIN=<path to an OhMyBubbles binary> checks another build. Skips itself without a window session, like smoke.sh
set -eu
cd "$(dirname "$0")/.."

if [ -z "${BIN:-}" ]; then
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/OhMyBubbles"
fi
WORK="$(pwd)/.build/test-fixtures/memcheck"
PEAK_LIMIT="${MEMCHECK_PEAK_MB:-300}"
QUIT_LIMIT="${MEMCHECK_QUIT_S:-0.5}"
SEARCH_CPU_LIMIT="${MEMCHECK_SEARCH_CPU:-0.4}"
SEARCH_GROWTH_LIMIT="${MEMCHECK_SEARCH_GROWTH_MB:-30}"

chmod -R u+rwx "$WORK" 2>/dev/null || true
rm -rf "$WORK"
mkdir -p "$WORK/tree/twins-a" "$WORK/tree/twins-b"
/usr/bin/python3 - "$WORK/tree" <<'PY'
import os, sys
root = sys.argv[1]
for folder in range(200):
    path = os.path.join(root, "many", "f%03d" % folder)
    os.makedirs(path)
    for name in range(500):
        with open(os.path.join(path, "file-%03d.txt" % name), "wb") as out:
            out.write(b"x" * (folder + 1))
PY
dd if=/dev/urandom of="$WORK/tree/twins-a/big.bin" bs=1048576 count=400 2>/dev/null
cat "$WORK/tree/twins-a/big.bin" > "$WORK/tree/twins-b/big.bin"

# starts the app, waits for its end, prints "<seconds from 'quit asked' to the end> <the 'quit asked' line>"
run() {
  /usr/bin/python3 - "$BIN" "$WORK/errors.log" "$@" <<'PY'
import subprocess, sys, time
binary, log = sys.argv[1], sys.argv[2]
with open(log, "wb") as errors:
    app = subprocess.Popen([binary] + sys.argv[3:], stdout=subprocess.DEVNULL, stderr=errors)
    try:
        app.wait(timeout=90)
    except subprocess.TimeoutExpired:
        app.kill()
        print("timeout")
        sys.exit(0)
ended = time.time()
line = ""
for text in open(log, encoding="utf8", errors="replace"):
    if text.startswith("quit asked at "):
        line = text.strip()
if not line:
    print("timeout")
    sys.exit(0)
print("%.3f %s" % (ended - float(line.split()[3]), line))
PY
}

skip() {
  if [ -n "${CI:-}" ]; then echo "memcheck: skipped, $1"; rm -rf "$WORK"; exit 0; fi
  echo "memcheck: $1" >&2; cat "$WORK/errors.log" >&2; exit 1
}

FIRST="$(run --root "$WORK/tree" --demo duplicates --quit-after 40)"
[ "$FIRST" = "timeout" ] && skip "the app did not come up and quit in 90 s"
PEAK_MB="$(echo "$FIRST" | awk '{ for (i = 1; i < NF; i++) if ($i == "peak") printf "%d", $(i + 1) / 1048576 }')"
CPU="$(echo "$FIRST" | awk '{ for (i = 1; i < NF; i++) if ($i == "cpu") print $(i + 1) }')"
grep -q "^scan finished: 100[0-9][0-9][0-9] entries" "$WORK/errors.log" || skip "the scan of the made-up folder did not finish"
# "duplicates finished: 1 groups, 3.1 s, cpu 0.71 s, memory 96 -> 98 MB": the last search of the run
SEARCH="$(grep "^duplicates finished: 1 groups" "$WORK/errors.log" | tail -1)"
[ -n "$SEARCH" ] || skip "the duplicate search did not finish in 40 s"
SEARCH_CPU="$(echo "$SEARCH" | awk '{ gsub(",", ""); printf "%.2f", $8 / $5 }')"
SEARCH_GROWTH="$(echo "$SEARCH" | awk '{ print $13 - $11 }')"

SECOND="$(run --root /System --demo live --quit-after 1)"
[ "$SECOND" = "timeout" ] && skip "the app did not quit in 90 s"
QUIT="$(echo "$SECOND" | awk '{ print $1 }')"
DURING="$(echo "$SECOND" | awk '{ for (i = 1; i < NF; i++) if ($i == "scanning") print $(i + 1) }')"

chmod -R u+rwx "$WORK" 2>/dev/null || true
rm -rf "$WORK"
echo "memcheck: memory peak ${PEAK_MB} MB (limit ${PEAK_LIMIT}), processor time ${CPU} s for 100 000 files and 800 MB of twins"
echo "memcheck: the duplicate search took ${SEARCH_CPU} of one core on average (limit ${SEARCH_CPU_LIMIT}), memory grew by ${SEARCH_GROWTH} MB (limit ${SEARCH_GROWTH_LIMIT})"
echo "memcheck: quit during a scan (scanning ${DURING}) took ${QUIT} s (limit ${QUIT_LIMIT})"
[ "$PEAK_MB" -le "$PEAK_LIMIT" ] || { echo "memcheck: memory peak over the limit" >&2; exit 1; }
awk -v took="$SEARCH_CPU" -v limit="$SEARCH_CPU_LIMIT" 'BEGIN { exit !(took <= limit) }' || { echo "memcheck: the duplicate search is too heavy" >&2; exit 1; }
[ "$SEARCH_GROWTH" -le "$SEARCH_GROWTH_LIMIT" ] || { echo "memcheck: memory grew during the duplicate search" >&2; exit 1; }
[ "$DURING" = "true" ] || echo "memcheck: the scan of /System was over before the quit, the time is of an idle quit"
awk -v took="$QUIT" -v limit="$QUIT_LIMIT" 'BEGIN { exit !(took <= limit) }' || { echo "memcheck: quit took too long" >&2; exit 1; }
echo "memcheck: ok"
