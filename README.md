# Oh my Bubbles

See what fills your Mac's disk as bubbles: the bigger the bubble, the more space it takes. Click a bubble to open it,
select what you do not need and remove it (always asked twice). A free, local macOS app: no App Store, no account,
nothing leaves your Mac

## Start

Today the app is built on your Mac. It needs macOS 26 and Xcode (or the Xcode command line tools). From any folder:

```sh
git clone https://github.com/daggerok/oh-my-bubbles-macos-disk-analyzer
make -C oh-my-bubbles-macos-disk-analyzer run
```

Next time just type `oh-my-bubbles` in a terminal, or open "Oh my Bubbles" from Spotlight or `~/Applications`

Update: `git pull` and `make run` again. Remove the app: `make uninstall`

### One command, no Xcode (coming soon)

Not working yet: there is no published release so far. When the first one is out, a Mac with macOS 26 needs only
this line in the Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/daggerok/oh-my-bubbles-macos-disk-analyzer/main/install.sh | sh
```

- It downloads the ready app, puts it into `~/Applications` and adds the `oh-my-bubbles` command. Nothing needs an
  administrator password
- The first launch asks once for Full Disk Access (see below), nothing else. A download made this way is not
  stopped by the "app from an unidentified developer" question
- Update: quit the app and run the same line again. Full Disk Access stays
- Remove: the same line ending with `| sh -s -- --uninstall`
- Later the app may get a paid Apple Developer ID and notarization (a DMG without any warning). The line above
  stays the same

## First launch

The app shows the disk at once and asks one thing: Full Disk Access. Press "Open System Settings", turn on the
switch next to Oh my Bubbles, press "Relaunch". It never asks again, also after updates. "Not now" works too: the
protected folders then show as locked bubbles

## Use

- The first bubble is your disk: used, total, available. Click it
- Every bubble is a folder or a file, the bigger the more space it takes, the biggest sits in the middle. Click a
  folder to go inside: it spreads like water over the whole window, breaks into drops, and the drops grow into
  what is inside. Below the disk the bubbles use the whole window, not one circle
- Back and forward: the arrows, the side buttons of the mouse, a two-finger swipe, Cmd-[ and Cmd-]. Up: Cmd-Up or
  a click on the empty space between the bubbles. The path on top is clickable
- The bubbles never change size when a panel or a message shows: those float over the picture. Only the size of
  the window decides how big the bubbles are
- Point at a bubble to see its name, path, size on disk, files inside, and notes
- Click a file or an app: its card stays, with Show in Finder, Copy Path and Remove. An app or a library is one
  bubble; "Show Contents" on its card goes inside. A right click on any bubble gives the same actions
- "N smaller items" is everything too small to draw. Click it to see those
- The arrows button on top chooses who sits in the middle: biggest, newest, oldest, by name
- While a scan runs the line at the bottom tells how much is read and which folder is being read. Click the line to
  see what every scanner thread reads. The small ring at its start shows how far the scan is; a click on it (or Esc)
  stops the scan and keeps what was read. Folders still being read have a breathing ring
- While a scan fills the picture in, the bubbles stay where they are and only grow
- A blue "N folders could not be read" in that line means folders that belong to you and still could not be read;
  click it for the full list with a filter and "Copy list". Folders of macOS, of admin tools (a VPN client, a
  security agent) and of other users of this Mac are closed on purpose: they sit folded at the end of that list,
  each kind named (the small shield opens it when there is nothing else), and are not counted as a problem
- The next launch shows the last picture at once and reads again only the folders that changed since
- The window starts as a square around the bubble. Move and resize it as you like, the bubbles refit and the size is
  remembered; Window -> Fit to Bubble (Cmd-Option-0) brings the square back
- Cmd-R reads the folder on screen again; at the top level it scans the whole disk (also Cmd-Shift-R anywhere)
- The panels over the picture (threads, selection, cards, notices) are a little see-through, so the circle and the
  bubbles behind them stay visible

## Always fresh

- The picture follows the disk by itself: a new, changed or removed file shows within seconds, no rescan needed. The
  line at the bottom says "Up to date · changes on the disk show by themselves"
- After a day or a week the app asks macOS what changed while it was closed and reads only those folders, quietly.
  Cmd-Shift-R still scans everything
- The app never starts a scan of the whole disk by itself (only when there is no picture yet). When too much changed
  to catch up, the line says "Scanned 13 h ago · not refreshed since - Cmd-Shift-R scans again" and waits for you.
  Settings -> Scanning -> "Refresh the picture automatically" lets it scan by itself again
- Settings -> "Follow changes on the disk" turns the following off
- One folder or another disk: `oh-my-bubbles ~/Downloads`, or File -> Scan Folder... (Cmd-O), or drop a folder on the
  window. It opens in a window of its own and starts with that folder as the first bubble, the way the disk does;
  the ring shows its share of the disk. Any way of typing the path works: `oh-my-bubbles .`, `oh-my-bubbles ../other`,
  a link to a folder
- One file: `oh-my-bubbles ~/Downloads/film.mov` shows one bubble of that file with its size; there is nothing to open
- A path that is not there: the app shows the whole disk and says "'...' is not a folder or a file, showing the
  whole disk"
- Find by name: the magnifier or Cmd-F, type a part of the name, click a result to see it among its neighbours.
  Files under 1 MB are not found by name
- The folder as a list: the list button or Cmd-Option-L. Click a column to sort, click a row to mark its bubble,
  double click to open. VoiceOver reads this list

## Suggestions

The sparkles button or Cmd-Option-S opens what the app thinks could go, in plain words. Nothing is removed from
there: a check box puts the row into the normal selection, and Remove asks twice as always

- "Safe to remove": things apps and tools make again by themselves - caches of apps that are not running (never of a
  running app), build folders of projects you have not touched for a month, Xcode build results, Homebrew downloads,
  extra copies of Java libraries, leftover browser copies. The Trash is shown as a hint: empty it in Finder
- "Remove if you really need the space": nothing breaks, but the row says what it costs - Docker and Podman images,
  AI models, the Java and Gradle libraries, iOS simulators and device files, folders of older JetBrains versions
- "You usually remove these": names you removed at least twice before; "Stop suggesting this name" forgets one
- "Check first": your own files, like old installers in Downloads. Never checked for you
- Never offered and refused everywhere, with the reason in plain words: macOS itself, Mail, Messages, passwords,
  calendars and contacts, Safari and Photos data, the homes of app data and settings
- Each row has a second line with the technical name and the path, and "Show on the picture"
- Settings -> Removal -> "Preselect safe items" checks the safe rows when the panel opens. It is off unless you turn it on

## Duplicates

After a scan the app quietly looks for files with the same content (1 MB or more). It only reads: one file at a
time, with the lowest priority for the processor and the disk, at about a quarter of one core, and steps aside for a
scan or a removal. On a big disk the first search takes a while; later ones are short

- The toolbar shows "Duplicates: 14 GB in 230 groups" once there is 100 MB or more to win; click it, or Cmd-Option-D
- Each group says "5 copies of IMG_001.jpg - keep one and free 3.2 GB" with the path and date of every copy
- Pick which copy stays: the newest, the oldest, the one with the shortest path, or click the circle of a copy
- "Select the others" puts the rest into the normal selection; Remove asks twice as always. Protected places are
  never offered
- "Merge into clones" keeps every copy where it is and lets them share one piece of the disk (APFS clones): the
  content is compared byte by byte first, nothing is removed
- Copies that are hard links or clones of each other "already share their space, removing them frees nothing" and
  are never counted
- A file with a twin has a second thin edge on the picture; the card of a folder says how much of duplicates lies inside
- Settings -> Scanning -> "Look for duplicates" turns the search off

## Settings

Cmd-, opens them: a window with tabs (General, Scanning, Removal, Removed items, Advanced), each tab scrolls when
it is long.
Every choice works at once and is remembered

- General: language (English or Russian, the whole app follows without a restart), appearance (Auto follows the Mac,
  Light, Dark), colors of the bubbles (Ocean, Sunset, Forest, Mono, Candy - each has a light and a dark set), bubbles
  per level, open at the folder you were in
- Scanning: scanner threads, refresh the picture automatically (off), follow changes on the disk, look for
  duplicates, limited mode (never asks for Full Disk Access)
- Removal: to the Trash or away for good, preselect safe items in Suggestions
- Removed items: everything you removed with the app, newest first: its name, where it was, its size, when, and
  where it is now (in the Trash, put back, deleted for good, gone from the Trash). "Put back" returns one item to
  its place, "Show in Finder" shows it. At the bottom: how much the Trash holds and two buttons, "Delete these from
  the Trash for good..." (only the items of this list) and "Empty the whole Trash..." (everything, also what other
  apps put there). Both ask twice, Cancel is the default answer
- Advanced: show what the app itself uses, the memory limit of the app, clear the cache of the last scan, show the
  removal log in Finder

## Resources: what the app itself takes

The app is a guest on your Mac: it never takes everything and it watches itself

- The small readout at the right end of the bottom line shows the memory and the processor the app uses right now,
  the same numbers as Activity Monitor. Click it for more: processor time, threads, how much was read from the disk.
  The thread panel shows the same while a scan runs. Settings -> Advanced hides the readout
- Memory: the app keeps under its own limit, 1.5 GB unless you pick another one in Settings -> Advanced (1 to 4 GB).
  A scan of 8 million files takes about 0.4 GB. Close to the limit (80%) the readout turns amber: the app drops lists
  it can make again, pauses the duplicate search and reads with half the threads. At the limit it turns red: the app
  stops the scan and says so in the bottom line
- Processor: a scan uses half of the fast cores of the Mac (4 of 8 on the Mac it was built on), at a priority below
  everything you do yourself. The duplicate search is one reader at the lowest priority that rests three quarters of the time
- It steps back by itself, and the bottom line says why: other apps are busy, the Mac is hot, the Mac is short of
  memory, Low Power Mode is on, or the app is in the background (half the threads; with the window hidden or
  minimized nothing is drawn either)
- Stop and Quit work at once: Cmd-Q during a scan ends the app in a fraction of a second. Nothing is lost: the next
  launch reads only what changed since the last saved picture

## Select many things

- Cmd-click a bubble, or press X on it, or use Select on its card or in the right click menu. Selected bubbles get
  a blue ring and a check mark. The line at the bottom shows how many items are selected, their size on disk and what
  removing them will really free (copies that share space are counted honestly)
- The selection stays while you walk through folders, back and forward. Select a folder and open it: everything
  inside is selected. Uncheck some items there and the folder becomes partly selected (dashed ring), it will stay on
  disk together with what you unchecked
- Review lists what is selected, biggest first: click a row to see the item in its folder, the check box drops it.
  Clear empties the selection. Cmd-A selects everything on screen
- Remove... on that line (or Cmd-Delete) removes the whole selection through the same two questions

## Keyboard

- Down and Up move a ring to the next and the previous bubble of the level, in the order of the sort (biggest first
  unless you chose newest, oldest or by name; "N smaller items" is last). The first Down lands on the first bubble.
  The ends hold: Down on the last bubble stays there
- Return (or Cmd-Down) opens the folder under the ring, or shows the card of a file
- Left arrow or Delete goes back, Right arrow goes forward: into the folder you just left, whichever way you left it
  (Left, Delete, a click on the empty space, Cmd-Up). Cmd-[ and Cmd-] do the same
- Back in a level the ring is on the folder you came out of, so Down and Up go on from there
- Tab and Shift-Tab walk the same order and go around
- X selects or deselects, Cmd-A selects all, Cmd-Shift-A clears, Cmd-C copies the path
- Cmd-Delete removes the selection, or the bubble under the ring when nothing is selected. Cmd-Z puts the last
  removal back
- Esc closes the card or drops the ring. A mouse click never leaves a ring behind. VoiceOver says the name and size
  of the bubble under the ring
- The View menu names these keys next to Back, Forward, Open, Next Item and Previous Item

## Remove

- Remove is on the card of a clicked file, in the right click menu, and on Cmd-Delete. It always asks twice:
  "Do you want to remove ...?" -> "Yes, I want to remove" -> "Are you sure?" -> "Yes, I'm sure". Return and Esc
  cancel in both
- By default the item moves to the Trash and keeps its full path there: `/Users/you/Downloads/old` lands in
  `~/.Trash/Users/you/Downloads/old`, so you always see where it was. Nothing else is written into the Trash. If that
  place in the Trash is taken, the app refuses and says so: empty the Trash or move the old one first
- Undo (the button in the message, or Cmd-Z) puts the last removal back. The Trash frees no space until you empty it:
  Settings -> Removed items does that, for the items of the app or for the whole Trash
- "Delete permanently" in the first dialog removes for good and frees the space at once; no undo
- Never removed: macOS itself, the standard folders (Applications, Library, your home, Desktop, Documents and the
  like), anything protected by macOS, files in iCloud that are not on this Mac, the app itself. The card says why
- Try it safely first: `oh-my-bubbles --dry-run` shows both dialogs and writes what it would do to the log, nothing
  is touched. The log of every removal is `removals.jsonl` in
  `~/Library/Application Support/io.github.daggerok.ohmybubbles`

## What the sizes mean

- A size is the space on disk, not the length of the file: a sparse 900 GB disk image that holds 140 GB shows 140 GB
- Copies that share their space (APFS clones, hard links) are counted once: one copy holds the bytes, the others
  show little or nothing and say so
- "Hidden space", "macOS" and "Other system volumes" are space no folder of yours accounts for; with them the
  picture adds up to what the disk reports as used

## Status

Release 1.4.0: everything above

| Release | What you get |
|---|---|
| 2.0 Quick Look | preview files like Finder |
| 3.0 Inside archives | see what is inside a zip without unpacking it |

## For developers

```sh
make build    # debug build
make test     # swift test
make app      # dist/Oh my Bubbles.app, signed with your Apple Development identity when there is one
make run      # app + install to ~/Applications + launcher ~/.local/bin/oh-my-bubbles + open
make smoke    # the app scans a made-up folder, draws a frame, removes and puts back one item there
make memcheck # the app on a made-up big folder: fails over 300 MB of memory or a quit longer than 0.5 s
make icon     # draws the app icon again from scripts/make-icon.swift
```

### Releases

Nothing publishes a release by itself: not a tag, not a merge. The first release comes when the owner has tested
the app and says so. The checklist for that day:

1. Once: `scripts/make-release-cert.sh` makes the self-signed certificate and prints the two `gh secret set`
   commands (`RELEASE_CERT_P12`, `RELEASE_CERT_PASSWORD`). Keep a copy of the certificate in a password manager and
   remove the folder it printed. The same certificate signs every release, which is why Full Disk Access survives
   an update; a new certificate means every user is asked again
2. The version is merged, tagged (`v1.4.0`) and its `Resources/Info.plist` says the same number
3. GitHub -> Actions -> release -> Run workflow: type the tag, leave "publish" off. The run builds, signs and
   keeps `OhMyBubbles.zip` as an artifact of the run. Without the secrets it says so and the app stays ad-hoc signed
4. Try the artifact: `OH_MY_BUBBLES_ZIP=~/Downloads/OhMyBubbles.zip sh install.sh`
   A zip saved by a browser carries the quarantine mark, so that copy may get the Gatekeeper question; the real
   install downloads with curl and has no such mark (checked: a curl download from GitHub has only
   `com.apple.provenance`, and the app installed by the command has no quarantine mark at all)
5. Run the workflow again with "publish" on: it creates the GitHub Release with the zip. From then on the one
   command of the Start section works, and the "coming soon" there goes away

`make run` keeps signing with your own Apple Development identity. An app from a release is signed with the
release certificate, so macOS sees the two as different apps for Full Disk Access: switching between them asks again

- Swift 6, Swift Package Manager only, no Xcode project and no third-party packages
- `Sources/BubbleCore` pure logic with the tests, `Sources/BubbleScan` system calls, `Sources/OhMyBubbles` the app
- How it is built: `docs/architecture.md` and the measured numbers: `docs/benchmarks.md`
- Signing with a stable identity keeps the Full Disk Access grant across rebuilds; an ad-hoc signature would lose it
  on every build

License: MIT
