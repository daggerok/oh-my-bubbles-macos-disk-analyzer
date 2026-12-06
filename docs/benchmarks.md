# Benchmarks (milestone 0)

Measured on the owner's Mac, 2026-12-04: Apple Silicon with 12 cores (8 performance), 32 GB of memory, macOS 26.7.3,
Swift 6.4.2, internal APFS disk. The machine was busy with other work during the runs, so read the numbers as
"at least this fast"

Run them again from any folder:

```sh
swift run -c release --package-path <repo> BubbleBench scan /System/Volumes/Data 8 standard limited cache
swift run -c release --package-path <repo> BubbleBench shares <folder>
```

## 1. Scanner

Whole Data volume in limited mode (the protected home folders are not opened, so macOS asks nothing):
4 973 725 entries in 659 032 folders, 393 GB on disk

| Threads | Asked per entry | Seconds | Entries per second | Peak memory |
|---|---|---|---|---|
| 1 | standard | 99.0 | 50 000 | 156 MB |
| 4 | standard | 30.9 | 161 000 | 222 MB |
| 8 | standard | 23.7 | 210 000 | 240 MB |
| 8 | standard, first run after other work | 27.2 | 183 000 | 231 MB |
| 12 | standard | 27.1 | 183 000 | 220 MB |
| 8 | standard + private size | 50.7 | 98 000 | - |

What it means
- 8 threads (the performance cores) is the right pool size: 12 threads are slower than 8
- 5 million entries take 24 to 27 s, inside the plan's target of about 30 s
- The cost is per folder more than per file: about 30 microseconds to open, list and close one folder on one
  thread, and this disk has a folder for every 7.5 entries
- Memory stays at 240 MB for 5 million files (plan budget: 300 MB). The tree keeps 1.2 million nodes, because
  files under 1 MiB fold into one record per folder
- `getattrlistbulk` does return the APFS extras in the same call: clone id, clone reference count, link id,
  sparse flag. They cost about 15% of scan time
- Private size (`ATTR_CMNEXT_PRIVATESIZE`) also comes back, but it alone makes the scan 2 to 3 times slower. The
  scan does not ask for it. A file the file system reports as a full clone (clone reference count above 1)
  shares all its blocks, so the group is counted once without it; the exact private size is read per file only
  where it is shown or removed
- Clones are common, not exotic: in the owner's code folder 848 013 of 1 537 772 files are full clones (package
  manager copies). Counting every copy gives 75.3 GB, counting each clone group once gives 62.1 GB

Cache of that scan (1.2 million nodes)

| Step | Time | Size |
|---|---|---|
| Save, LZFSE | 2.98 s, in the background | 15.5 MB |
| Load and decode | 0.07 s | - |

Whole Data volume inside the app with Full Disk Access (nothing skipped): 9 470 172 entries in 1 379 472 folders,
572 GB on disk

| What | Result |
|---|---|
| Full scan, 8 threads | 50.9 s, 186 000 entries per second |
| The same scan while macOS napped the app (window in the background, before the fix) | 122 s |
| The same folder in the app and in BubbleBench (1.97 million entries) | 12.4 s against 12.1 s: the window costs nothing |
| Cache of that scan | 2 531 683 nodes, 30 MB on disk |
| Relaunch: cache read, decoded and on screen | 0.14 s |
| Memory after the scan | 504 MB resident |

What it means
- The whole disk of this Mac is 9.5 million entries, twice the plan's example, and takes 51 s: the same speed
  per entry as the 5 million of the first table
- An app whose window is covered gets napped by macOS: the same scan took 122 s that way. The app now holds a
  "user initiated" activity while a scan runs, which switches the nap off
- A relaunch never waits for any of it: the last picture is on screen in 0.14 s and the fresh scan runs behind
  it, with the status line telling how far it is
- Memory follows the node count (2.5 million nodes here), about 200 bytes per node all in. Above the plan's 300 MB
  budget on this disk; the budget was set for 5 million entries

## 2. Canvas

`OhMyBubbles --bench-canvas`: 10 000 circles and 300 text labels, ten camera zooms of 0.32 s, on the built-in
120 Hz screen

| What | Result |
|---|---|
| Frames per second during the zooms | 120 |
| Frame time median, 95th percentile, worst | 8.33 ms, 8.99 ms, 9.33 ms |
| Circles in one draw call | 10 001 |
| Packing 10 000 circles (release build) | 183 ms, off the frame path |

A level shows at most 250 bubbles plus previews (about 3 000 circles), so there is a wide margin

## 3. Signing and Full Disk Access

- `make app` twice with a source change in between: the designated requirement printed by `codesign -d -r-` is
  identical both times (bundle id plus the Apple Development certificate), and holds no hash of the binary
- The owner turned Full Disk Access on once on 2026-12-04; the app was rebuilt and reopened several times after
  that and kept scanning Documents and Downloads without a question

## 4. What the app itself takes (release 1.3.2, R24 and R25)

On 2026-12-05 the owner's Mac (32 GB of memory, 8 fast and 4 efficiency cores) killed other apps to find memory:
the system reports Oh my Bubbles as the largest process with 85.9 GB (5 631 636 pages of 16 KB) and 4 089 s
of processor time. The cache of the whole disk is 24.8 MB, so the tree was never the problem

### Root cause 1: the duplicate search kept every file it read

`FileHasher` read files with `FileHandle.read(upToCount:)` in pieces of 1 MB. Every piece is an autoreleased
object, and on the worker threads of the search nothing released them while files were being read: the memory of
the app grew by the size of everything it hashed and did not come back. One reader per core (`concurrentPerform`)
kept all cores busy on top of that

| Measured (release build, `phys_footprint`) | Before (1.3.1) | After (1.3.2) |
|---|---|---|
| Two equal files of 3 GB, memory peak | 4 590 MB, 3 573 MB still held when idle | 93 MB |
| `make memcheck`: 100 000 small files and two equal files of 400 MB, memory peak | 936 MB | 105 MB |
| Readers of the duplicate search | one per core (12) | 2, lowest priority |

The fix: plain `read` into one buffer that is used again (`FileHasher.Reader`), no Foundation in the loop, the
file cache of the system bypassed (`F_NOCACHE`) so the search does not push other apps out of it

### Root cause 2: the quit wrote the whole disk on the main thread

On quit 1.3.1 tidied the tree and wrote the cache before it let go. Measured on a tree of 8 million entries
(`BubbleBench scan ~ 4 standard cache`): tidying 0.74 s, writing 4.76 s, together 5.5 s of a frozen app

| Measured | Before (1.3.1) | After (1.3.2) |
|---|---|---|
| Work on the main thread at quit, 8 million entries | 5.5 s | none |
| Quit one second into a scan of /System (`make memcheck`) | not measured | 0.02 s |

The fix: quit only tells every job to stop. The cache on disk is the last finished picture together with the file
system event it is true up to; it is written after every scan and at most once a minute while the disk is followed
(five minutes before), and the next launch reads what changed since

### The scan as a neighbour

Home folder of the owner, 7.98 million entries, 442 GB, warm file cache, the app with its window

| Measured | Before (1.3.1) | After (1.3.2) |
|---|---|---|
| Scanner threads, priority | 8, user initiated | 4 (half of the fast cores), utility |
| Processor of the app, average and peak (100% is one core) | 482%, 656% | 199%, 287% |
| Time of the scan | 43.6 s | 61.8 s |
| Memory peak | 429 MB | 391 MB |

The scan takes 40% longer and leaves ten of the twelve cores to everything else

### Guard rails

- Memory limit of the app, 1.5 GB by default. Checked: a run with `--memory-limit-mb 220` on the home folder halved
  the threads at 215 MB and stopped the scan at 250 MB with the reason in the status line; the memory stayed at 232 MB
- Leftovers of folders read again (`FileTree.graft`) are tidied before they pass a quarter of the tree; before, the
  tidy copy was thrown away whenever a new round had started meanwhile, so on a busy disk the tree could only grow.
  The rule is tested; its effect over hours of following a busy disk was not measured
- `make memcheck` fails above 300 MB of memory or 0.5 s of quit

## 5. Quiet and light (release 1.3.3, R27 and R31)

### What started a whole-disk refresh by itself

Four places in the code called a full scan on their own, all of them about following the disk falling behind:
no usable history at launch, the catch-up after a launch (more than 20 000 changed folders, events dropped by the
file system, or no end of the history within 20 s), dropped events while the app runs, and more than 3 000 folders
to read again in one round. Measured on the owner's Mac during an ordinary working hour: the file system reported
2 717 changed folders in the 116 s of one home scan, about 1 400 a minute. At that pace the limit of 20 000 is
passed after a quarter of an hour with the app closed, so nearly every launch ended in "refreshing..." and a full
scan. A quit in the middle of a scan made it worse: the saved picture and its event stay old

Since 1.3.3 none of these starts a scan when there is a picture, unless "Refresh the picture automatically" is on
(off by default). The picture stays, the status line says it was not refreshed, Cmd-Shift-R scans. Which of the
four fired is printed to stderr ("whole-disk refresh asked: ..."). Not measured: which one fired in each of the
owner's cases, the app of that day wrote no such line

### The duplicate search

Home folder of the owner, about 20 000 candidate files, the app with its window, another copy of the app busy
on the same Mac during both runs

| Measured | Before (1.3.2) | After (1.3.3) |
|---|---|---|
| Readers | 2, background priority | 1, background priority, disk at the throttled policy |
| Processor of the whole app while it searches (100% is one core) | 90% to 230% here; 105% to 186% on the owner's screenshots | 15% to 25% |
| Memory while it searches | 219 -> 247 MB here in 80 s; 557 -> 697 MB on the owner's screenshots | 236 to 243 MB over 6 minutes, flat |
| A busy Mac | paused the search, and it started over from the first file every time | does not pause it; a stopped search keeps what it read |

The memory that grew was per file: the hex text of every hash went through Foundation (`String(format:)`, 64
autoreleased strings a file) and nothing drained them while the reader stayed in its loop. Now every file has its
own autorelease pool and the hex is plain Swift. The price: the first search of a big disk takes much longer (it did
not finish in the 6 minutes of this run); the hashes are kept, so it goes on after a pause and later searches are short

`make memcheck` now also fails when the search takes more than 0.4 of one core on average or the memory grows by
more than 30 MB while it searches


### Memory while idle (owner's finding in 1.3.2: "1 GB · 1%" after hours open)

Measured on the home folder (7.7 million records, 427 GB), the built app started directly, memory as `footprint`
reports it every 2 s

| Run | Memory |
|---|---|
| Scan (72 s) and duplicate search (231 s) done, then idle 17 minutes, following the disk off | 380 MB, the same in every sample |
| Idle 45 minutes with following on (11 885 small re-reads of changed folders), tidy at a quarter of leftovers | 460 to 719 MB, up and down, no climb over the 45 minutes |
| The same with the tidy at a tenth of leftovers (this release), 5.5 minutes only: the run was cut short | 483 to 544 MB |

- What holds the memory: the tree itself (about 50 bytes a record, so 380 MB here and more for a whole disk), plus
  the old records of every folder that was read again. They stay in the tree until it is tidied (`FileTree.graft`,
  `ResourcePolicy.compactionDue`), and the tidy needs the old and the new tree at once for a moment. That is the
  saw shape; duplicate groups, the hash memory, the history of levels and the label layers did not grow in the runs
- Changed in 1.3.3: the tidy starts at a tenth of leftovers instead of a quarter
- Not reached: "well under 500 MB" with following on. The tree of 7.7 million records alone is 380 MB, a whole
  disk is bigger. Getting lower needs a tree that reuses the freed records in place, which is not built
- Not measured: a whole-disk run of an hour with following on, and the last row for longer than 5.5 minutes
