# Oh my Bubble

See what fills your Mac's disk as bubbles: the bigger the bubble, the more space it takes. Click a bubble to open it,
select what you do not need and remove it (always asked twice). A free, local macOS app: no App Store, no account,
nothing leaves your Mac

## Start

Needs a Mac with macOS 26 and Xcode (or the Xcode command line tools). From any folder:

```sh
git clone https://github.com/daggerok/oh-my-bubbles-macos-disk-analyzer
make -C oh-my-bubbles-macos-disk-analyzer run
```

Next time just type `ohmybubble` in a terminal, or open "Oh my Bubble" from Spotlight or `~/Applications`

Update: `git pull` and `make run` again. Remove the app: `make uninstall`

## First launch

The app shows the disk at once and asks one thing: Full Disk Access. Press "Open System Settings", turn on the
switch next to Oh my Bubble, press "Relaunch". It never asks again, also after updates. "Not now" works too: the
protected folders then show as locked bubbles

## Use

- The first bubble is your disk: used, total, available. Click it
- Every bubble is a folder or a file, the bigger the more space it takes, the biggest sits in the middle. Click a
  folder to go inside; the bubbles you saw inside it grow into the new picture
- Back and forward: the arrows, the side buttons of the mouse, a two-finger swipe, Cmd-[ and Cmd-]. Up: Cmd-Up or
  a click outside the big circle. The path on top is clickable
- Point at a bubble to see its name, path, size on disk, files inside, and notes
- "N smaller items" is everything too small to draw. Click it to see those
- The arrows button on top chooses who sits in the middle: biggest, newest, oldest, by name
- While a scan runs the line at the bottom tells how far it is and which folder is being read. Click the line to
  see what every scanner thread reads. Stop keeps what was read. Folders still being read have a breathing ring
- The next launch shows the last picture at once and refreshes it behind

## What the sizes mean

- A size is the space on disk, not the length of the file: a sparse 900 GB disk image that holds 140 GB shows 140 GB
- Copies that share their space (APFS clones, hard links) are counted once: one copy holds the bytes, the others
  show little or nothing and say so
- "Hidden space", "macOS" and "Other system volumes" are space no folder of yours accounts for; with them the
  picture adds up to what the disk reports as used

## Status

Release 0.1 "Look": everything above. Nothing can be removed yet

| Release | What you get |
|---|---|
| 0.2 Remove | remove one item, to the Trash under its full original path, always two confirmations, undo |
| 1.0 Select | select many items across folders, the selected size always visible, remove them together |
| 1.1 Fresh | live updates, open any folder, search, Russian |
| 2.0 Quick Look | preview files like Finder |
| 3.0 Inside archives | see what is inside a zip without unpacking it |

## For developers

```sh
make build    # debug build
make test     # swift test
make app      # dist/Oh my Bubble.app, signed with your Apple Development identity when there is one
make run      # app + install to ~/Applications + launcher ~/.local/bin/ohmybubble + open
make smoke    # the app scans a made-up folder, draws a frame, reports the level
```

- Swift 6, Swift Package Manager only, no Xcode project and no third-party packages
- `Sources/BubbleCore` pure logic with the tests, `Sources/BubbleScan` system calls, `Sources/OhMyBubble` the app
- How it is built: `docs/architecture.md` and the measured numbers: `docs/benchmarks.md`
- Signing with a stable identity keeps the Full Disk Access grant across rebuilds; an ad-hoc signature would lose it
  on every build

License: MIT
