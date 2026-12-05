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
