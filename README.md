# Oh my Bubbles

See what fills your Mac's disk as bubbles: the bigger the bubble, the more space it takes. Click a bubble to open it,
select what you do not need and remove it (always asked twice). A free, local macOS app: no App Store, no account,
nothing leaves your Mac

Русская версия: [README.ru.md](README.ru.md)

## Contents

- [Install](#install) - [Update](#update) - [Remove the app](#remove-the-app) - [First launch](#first-launch)
- [Use](#use) - [Always fresh](#always-fresh) - [Open a folder, a file or another disk](#open-a-folder-a-file-or-another-disk)
- [Suggestions](#suggestions) - [Duplicates](#duplicates) - [Select many things](#select-many-things)
- [Remove](#remove) - [Removed items and the Trash](#removed-items-and-the-trash) - [Keyboard](#keyboard)
- [Settings](#settings) - [Resources: what the app itself takes](#resources-what-the-app-itself-takes)
- [Command line](#command-line) - [Where the app keeps its files](#where-the-app-keeps-its-files)
- [When something is wrong](#when-something-is-wrong) - [What the sizes mean](#what-the-sizes-mean)
- [Status and plans](#status-and-plans) - [For developers](#for-developers) - [Releases](#releases)

## Install

Needs a Mac with macOS 26 or newer

### Today: build it on your Mac

Needs Xcode (or the Xcode command line tools). From any folder:

```sh
git clone https://github.com/daggerok/oh-my-bubbles-macos-disk-analyzer
make -C oh-my-bubbles-macos-disk-analyzer run
```

This builds the app, puts it into `~/Applications`, adds the `oh-my-bubbles` command to `~/.local/bin` and opens the
app. Next time type `oh-my-bubbles` in a terminal, or open "Oh my Bubbles" from Spotlight or
`~/Applications`

If the terminal says `oh-my-bubbles: command not found`, `~/.local/bin` is not on your PATH. Add it once:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && exec zsh
```

### Soon: one command, no Xcode

Not working yet: there is no published release so far. When the first one is out, this one line in the Terminal is
all it takes:

```sh
curl -fsSL https://raw.githubusercontent.com/daggerok/oh-my-bubbles-macos-disk-analyzer/main/install.sh | sh
```

- It downloads the ready app, puts it into `~/Applications` and adds the `oh-my-bubbles` command. No administrator
  password, no Xcode
- The first launch asks once for Full Disk Access (see [First launch](#first-launch)), nothing else. A download made
  by this command is not stopped by the "app from an unidentified developer" question
- The app is signed with the project's own certificate, not with a paid Apple Developer ID. If you download the zip
  from the Releases page in a browser instead, macOS says it cannot check the developer: open System Settings ->
  Privacy & Security and press "Open Anyway", once
- A paid Developer ID and notarization (a DMG without any warning) may come later. The line above stays the same

## Update

- Built on your Mac: `git pull`, then `make run` in the repo folder. Full Disk Access stays
- Installed by the one command: quit the app (Cmd-Q) and run the same line again. Full Disk Access stays

## Remove the app

- Built on your Mac: `make uninstall` in the repo folder
- Installed by the one command: the same line ending with `| sh -s -- --uninstall`

Both remove the app and the `oh-my-bubbles` command. Your settings, the saved picture of the disk and the removal log
stay, so a new install starts where you left off. To remove them too, quit the app and run:

```sh
defaults delete io.github.daggerok.ohmybubbles
rm -rf ~/Library/Caches/io.github.daggerok.ohmybubbles
rm -rf ~/Library/Application\ Support/io.github.daggerok.ohmybubbles
tccutil reset SystemPolicyAllFiles io.github.daggerok.ohmybubbles
```

The last line takes Oh my Bubbles out of System Settings -> Privacy & Security -> Full Disk Access

## First launch

The app shows the disk at once and asks one thing: Full Disk Access. Press "Open System Settings", turn on the
switch next to Oh my Bubbles, press "Relaunch". It never asks again, also after updates. "Not now" works too: the
protected folders then show as locked bubbles

Changed your mind later? System Settings -> Privacy & Security -> Full Disk Access, the switch next to Oh my
Bubbles, then quit and open the app again. Settings -> Scanning -> "Limited mode" makes the app never ask at all

## Use

- The first bubble is your disk: used, total, available. Click it
- Every bubble is a folder or a file, the bigger the more space it takes, the biggest sits in the middle. Click a
  folder to go inside: it spreads like water over the whole window, breaks into drops, and the drops grow into
  what is inside. Below the disk the bubbles use the whole window, not one circle
- Back and forward: the Left and Right arrows, the buttons on top, the side buttons of the mouse, a two-finger swipe,
  Cmd-[ and Cmd-]. Up: Delete, Cmd-Up or a click on the empty space between the bubbles; Right takes you back into
  the folder you left. The path on top is clickable
- The bubbles never change size when a panel or a message shows: those float over the picture and are a little
  see-through, so the bubbles behind stay visible. Only the size of the window decides how big the bubbles are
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
- The window starts as a square around the bubble. Move and resize it as you like, the bubbles refit and the size is
  remembered; Window -> Fit to Bubble (Cmd-Option-0) brings the square back
- Cmd-R reads the folder on screen again; at the top level it scans the whole disk (also Cmd-Shift-R anywhere)
- Find by name: the magnifier or Cmd-F, type a part of the name, click a result to see it among its neighbours.
  Files under 1 MB are not found by name
- The folder as a list: the list button or Cmd-Option-L. Click a column to sort, click a row to mark its bubble,
  double click to open. VoiceOver reads this list

## Always fresh

- The next launch shows the last picture at once, no waiting
- The picture follows the disk by itself: a new, changed or removed file shows within seconds, no rescan needed. The
  line at the bottom says "Up to date · changes on the disk show by themselves"
- After the app was closed it asks macOS what changed meanwhile and reads only those folders, quietly
- The app never starts a scan of the whole disk by itself (only when there is no picture yet). When too much changed
  to catch up, the line says "Scanned 13 h ago · not refreshed since - Cmd-Shift-R scans again" and waits for you.
  Settings -> Scanning -> "Refresh the picture automatically" lets it scan by itself again (off unless you turn it on),
  but not within 10 minutes after the last scan of the whole disk: until then the line only says the picture is old
- Settings -> Scanning -> "Follow changes on the disk" turns the following off: then the picture changes only when
  you scan

## Open a folder, a file or another disk

- `oh-my-bubbles ~/Downloads`, or File -> Scan Folder... (Cmd-O), or drop a folder on the window. It opens in a window
  of its own and starts with that folder as the first bubble, the way the disk does; the ring shows its share of the
  disk. Any way of typing the path works: `oh-my-bubbles .`, `oh-my-bubbles ../other`, a link to a folder, a path
  on an external disk like `/Volumes/Backup`
- One file: `oh-my-bubbles ~/Downloads/film.mov` shows one bubble of that file with its size; there is nothing to
  open (seeing inside archives comes in 3.0)
- A path that is not there: the app shows the whole disk and says "'...' is not a folder or a file, showing the
  whole disk"

## Suggestions

The sparkles button or Cmd-Option-S opens what the app thinks could go, in plain words. Nothing is removed from
there: a check box puts the row into the normal selection, and Remove asks twice as always

- "Safe to remove": things apps and tools make again by themselves - caches of apps that are not running (never of a
  running app), build folders of projects you have not touched for a month, Xcode build results, Homebrew downloads,
  extra copies of Java libraries, leftover browser copies. The Trash is shown too: Settings -> Removed items
  empties it
- "Remove if you really need the space": nothing breaks, but the row says what it costs - Docker and Podman images,
  AI models, the Java and Gradle libraries, iOS simulators and device files, folders of older JetBrains versions
- "You usually remove these": names you removed at least twice before; "Stop suggesting this name" forgets one
- "Check first": your own files, like old installers in Downloads. Never checked for you
- Never offered and refused everywhere, with the reason in plain words: macOS itself, Mail, Messages, passwords,
  calendars and contacts, Safari and Photos data, the homes of app data and settings, cloud drives, the inside of a
  Photos library
- Each row has a second line with the technical name and the path, and "Show on the picture"
- Settings -> Removal -> "Preselect safe items" checks the safe rows when the panel opens. It is off unless you turn
  it on

## Duplicates

After a scan the app quietly looks for files with the same content (1 MB or more). It only reads: one file at a
time, with the lowest priority for the processor and the disk, at about a quarter of one core, and steps aside for a
scan or a removal. On a big disk the first search takes a while; later ones are short

- The toolbar shows "Duplicates: 14 GB in 230 groups" once there is 100 MB or more to win; click it, or Cmd-Option-D
- Each group says "5 copies of IMG_001.jpg - keep one and free 3.2 GB" with the path and date of every copy
- Pick which copy stays: the newest, the oldest, the one with the shortest path, or click the circle of a copy
- "Select the others" puts the rest into the normal selection; Remove asks twice as always. Protected places are
  never offered
- The copy that stays is taken out of the selection. A copy is not removed when it, or the copy that stays for it,
  changed or disappeared after the search: scan again and select it again
- "Merge into clones" keeps every copy where it is and lets them share one piece of the disk (APFS clones): the
  content is compared byte by byte first, nothing is removed
- Copies that are hard links or clones of each other "already share their space, removing them frees nothing" and
  are never counted
- A file with a twin has a second thin edge on the picture; the card of a folder says how much of duplicates lies
  inside
- Settings -> Scanning -> "Look for duplicates" turns the search off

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

## Remove

- Remove is on the card of a clicked file, in the right click menu, and on Cmd-Delete. It always asks twice:
  "Do you want to remove ...?" -> "Yes, I want to remove" -> "Are you sure?" -> "Yes, I'm sure". Return and Esc
  cancel in both
- By default the item moves to the Trash and keeps its full path there: `/Users/you/Downloads/old` lands in
  `~/.Trash/Users/you/Downloads/old`, so you always see where it was. Nothing else is written into the Trash. If that
  place in the Trash is taken, the app refuses and says so: empty the Trash or move the old one first. An item on an
  external disk goes to the Trash of that disk, which the app creates when the disk has none
- Undo (the button in the message, or Cmd-Z) puts the last removal back. What could not be put back stays in the
  Trash and in the list, so you can try again. A window opened on one folder undoes only removals inside that folder
- "Delete permanently" in the first dialog removes for good and frees the space at once; no undo. If macOS stops
  halfway (a locked file, no rights), the app says "Partly deleted" and reads the folder again
- Never removed: macOS itself, the standard folders (Applications, Library, your home, Desktop, Documents and the
  like), anything protected by macOS, files in iCloud that are not on this Mac, all of iCloud Drive or
  another cloud drive at once, files inside a Photos library, the app itself. The card says why
- A folder inside a cloud drive can go, but the dialog warns that it goes from the cloud and your other devices too. When
  a folder holds files that are only in iCloud, the dialog says how many before the last button works
- Try it safely first: `oh-my-bubbles --dry-run` shows both dialogs and writes what it would do to the log, nothing
  is touched

## Removed items and the Trash

The Trash frees no space until it is emptied. Settings (Cmd-,) -> Removed items shows everything you removed with
the app, newest first:

- Its name, where it was, its size, when, and where it is now: in the Trash, put back, deleted for good, partly
  deleted, gone from the Trash
- "Put back" returns one item to its place, "Show in Finder" shows it
- At the bottom: how much the Trash holds and two buttons. "Delete these from the Trash for good..." deletes only the
  items of this list. "Empty the whole Trash..." deletes everything in the Trash, also what other apps put there.
  Both ask twice, Cancel is the default answer, and neither can be undone

## Keyboard

- Down and Up move a ring to the next and the previous bubble of the level, in the order of the sort (biggest first
  unless you chose newest, oldest or by name; "N smaller items" is last). The first Down lands on the first bubble.
  The ends hold: Down on the last bubble stays there
- Return (or Cmd-Down) opens the folder under the ring, or shows the card of a file
- Left arrow or Delete goes back, Right arrow goes forward: into the folder you just left, whichever way you left it
  (Left, Delete, a click on the empty space, Cmd-Up). Cmd-[ and Cmd-] do the same. Opening another folder clears the
  way forward, like in a browser
- Back in a level the ring is on the folder you came out of, so Down and Up go on from there
- Tab and Shift-Tab walk the same order and go around
- X selects or deselects, Cmd-A selects all, Cmd-Shift-A clears, Cmd-C copies the path
- Cmd-Delete removes the selection, or the bubble under the ring when nothing is selected. Cmd-Z puts the last
  removal back
- Esc closes the card or drops the ring. A mouse click never leaves a ring behind. VoiceOver says the name and size
  of the bubble under the ring
- Cmd-F finds by name, Cmd-Option-L shows the folder as a list, Cmd-Option-S opens Suggestions, Cmd-Option-D opens
  Duplicates, Cmd-O scans another folder, Cmd-R and Cmd-Shift-R scan again, Cmd-Option-0 fits the window to the
  bubble, Cmd-, opens Settings
- The View menu names these keys next to Back, Forward, Open, Next Item and Previous Item

## Settings

Cmd-, opens them: a window with tabs, each tab scrolls when it is long. Every choice works at once and is remembered

- General: language (English or Russian, the whole app follows without a restart), appearance (Auto follows the Mac,
  Light, Dark), colors of the bubbles (Ocean, Sunset, Forest, Mono, Candy - each has a light and a dark set), bubbles
  per level, open at the folder you were in
- Scanning: scanner threads, refresh the picture automatically (off), follow changes on the disk, look for
  duplicates, limited mode (never asks for Full Disk Access)
- Removal: to the Trash or away for good, preselect safe items in Suggestions
- Removed items: see [Removed items and the Trash](#removed-items-and-the-trash)
- Advanced: show what the app itself uses, the memory limit of the app, clear the cache of the last scan, show the
  removal log in Finder

## Resources: what the app itself takes

The app is a guest on your Mac: it never takes everything and it watches itself

- The small readout at the right end of the bottom line shows the memory and the processor the app uses right now,
  the same numbers as Activity Monitor; it changes every couple of seconds. Click it for more: processor time,
  threads, how much was read from the disk. The thread panel shows the same while a scan runs. Settings -> Advanced
  hides the readout
- Memory: the app keeps under its own limit, 1.5 GB unless you pick another one in Settings -> Advanced (1 to 4 GB).
  A scan of 8 million files takes about 0.4 GB. Close to the limit (80%) the readout turns amber: the app drops lists
  it can make again, pauses the duplicate search and reads with half the threads. At the limit it turns red: the app
  stops the scan and says so in the bottom line
- Processor: a scan uses half of the fast cores of the Mac (4 of 8 on the Mac it was built on), at a priority below
  everything you do yourself. The duplicate search is one reader at the lowest priority that rests three quarters
  of the time
- It steps back by itself, and the bottom line says why: other apps are busy, the Mac is hot, the Mac is short of
  memory, Low Power Mode is on, or the app is in the background (half the threads; with the window hidden or
  minimized nothing is drawn either)
- Stop and Quit work at once: Cmd-Q during a scan ends the app in a fraction of a second. Nothing is lost: the next
  launch reads only what changed since the last saved picture

## Command line

```sh
oh-my-bubbles                      # open the app at the whole disk
oh-my-bubbles <folder or file>     # open that folder or file as the first bubble, in a window of its own
oh-my-bubbles --dry-run            # removals show both questions and are only written to the log, nothing is touched
oh-my-bubbles --memory-limit-mb 800  # the memory limit of the app for this launch, in MB
```

The command opens the app through macOS (so the app, not the terminal, is what Full Disk Access is given to) and
returns at once. The options for checks and benchmarks are listed under [For developers](#for-developers)

## Where the app keeps its files

| What | Where |
|---|---|
| The app | `~/Applications/Oh my Bubbles.app` |
| The command | `~/.local/bin/oh-my-bubbles` |
| Settings | `~/Library/Preferences/io.github.daggerok.ohmybubbles.plist` (read with `defaults read io.github.daggerok.ohmybubbles`) |
| The saved picture of the disk (names of all files, so the next launch is instant) | `~/Library/Caches/io.github.daggerok.ohmybubbles`, Settings -> Advanced -> "Clear cache" empties it |
| The removal log (what, when, where it went; Undo and Removed items work from it) | `~/Library/Application Support/io.github.daggerok.ohmybubbles/removals.jsonl`, Settings -> Advanced shows it in Finder |

Nothing of it leaves the Mac. Nothing is written anywhere else, also not into the Trash besides what you remove

## When something is wrong

- **The picture is old or misses something**: Cmd-Shift-R scans the whole disk again, Cmd-R the folder on screen
- **The app asks for Full Disk Access again**: an app signed by another certificate counts as another app for
  macOS. This happens when you switch between a copy built on your Mac and one from a release, or after a new release
  certificate. Turn the switch on once more in System Settings -> Privacy & Security -> Full Disk Access
- **The switch is on, but folders still show as locked**: quit the app (Cmd-Q) and open it again; macOS gives the
  access only to a new launch. Still locked: remove Oh my Bubbles from that list with the minus button, open the app
  and allow it again
- **"N folders could not be read" in blue**: click it, "Copy list" and look at the paths. These are your own folders
  the app was not let into, usually because Full Disk Access is off
- **The Mac feels slow during a scan**: the app already steps back when other apps are busy. For less, lower
  Settings -> Scanning -> "Scanner threads"; the readout at the bottom right shows what the app takes
- **The readout turned amber or red**: the app is close to its memory limit and slowed down or stopped by itself.
  Raise the limit in Settings -> Advanced or scan a smaller folder (`oh-my-bubbles ~/Projects`)
- **A removal was refused**: the card or the message says why. "That place in the Trash is taken" means an item with
  the same full path is already in the Trash: empty the Trash or move the old one first
- **The window opened somewhere odd or too big**: Window -> Fit to Bubble (Cmd-Option-0)
- **`oh-my-bubbles: command not found`**: see the PATH line under [Install](#install)
- **Want to start from scratch**: quit the app and run the four commands under [Remove the app](#remove-the-app),
  then open the app again
- **Something else**: open an issue on GitHub with what you did, what you saw, a screenshot and the version from
  Oh my Bubbles -> About

## What the sizes mean

- A size is the space on disk, not the length of the file: a sparse 900 GB disk image that holds 140 GB shows 140 GB
- Copies that share their space (APFS clones, hard links) are counted once: one copy holds the bytes, the others
  show little or nothing and say so
- "Hidden space", "macOS" and "Other system volumes" are space no folder of yours accounts for; with them the
  picture adds up to what the disk reports as used

## Status and plans

Release 1.4.0: everything above. Every version is a tag on GitHub (`git tag` lists them)

| Release | What you get |
|---|---|
| 2.0 Quick Look | preview files like Finder |
| 3.0 Inside archives | see what is inside a zip without unpacking it |

## For developers

- Swift 6, Swift Package Manager only, no Xcode project and no third-party packages
- `Sources/BubbleCore` pure logic with the tests, `Sources/BubbleScan` system calls, `Sources/OhMyBubbles` the app
- How it is built: [docs/architecture.md](docs/architecture.md); the measured numbers: [docs/benchmarks.md](docs/benchmarks.md)

```sh
make build      # debug build
make test       # swift test
make app        # dist/Oh my Bubbles.app, signed with your Apple Development identity when there is one
make install    # make app + copy to ~/Applications + the oh-my-bubbles command in ~/.local/bin
make run        # make install + open the app
make smoke      # the app scans a made-up folder, draws a frame, removes and puts back one item there
make memcheck   # the app on a made-up big folder: fails over 300 MB of memory, a heavy duplicate search, or a quit longer than 0.5 s
make icon       # draws the app icon again from scripts/make-icon.swift
make uninstall  # removes the app and the command (settings, cache and log stay)
make clean      # removes .build and dist
```

- Signing: `make app` signs with your Apple Development identity when the keychain has one, so Full Disk Access
  survives every rebuild; without one the app is ad-hoc signed and loses the grant on each build. An app from a
  release is signed with the release certificate instead, and macOS counts the two as different apps
- Before a pull request: `swift build -c release`, `swift test`, `make smoke`, `make memcheck`. GitHub CI
  (`.github/workflows/ci.yml`, macOS 26) runs the same on every pull request, plus a check that two builds signed
  with one certificate keep the same designated requirement (`scripts/release-sign-check.sh`)
- Removal tests run only inside `.build/test-fixtures` with a made-up Trash (`--trash-root`), never on real files.
  Tests of external volumes make small disk images there, mount them in `/Volumes` and detach them at the end
- The launcher passes a path as one word, `--open=<path>`: AppKit takes a bare word for a document to open and then
  shows no window at all
- Options of the app binary for checks and benchmarks (`dist/Oh my Bubbles.app/Contents/MacOS/OhMyBubbles ...`):
  `--root <folder>` scan that folder (no saved picture: only the whole disk has one), `--smoke <folder>` the smoke run, `--out <file>` where a
  report goes, `--demo <name>` draws a prepared state (for example `usage`, `select`, `remove`), `--trash-root <folder>`
  a made-up Trash, `--path a/b` start inside, `--slow <x>` and `--freeze <0..1>` slow or stop the animations,
  `--quit-after <s>`, `--report-start`, `--bench-canvas`

## Releases

For the maintainer. Nothing publishes a release by itself: not a tag, not a merge. The `release` workflow
(`.github/workflows/release.yml`) starts only by hand, and only with "publish" on does it create a GitHub Release.
The first release comes when the app is tested and the owner says so

### Make a release

1. The version is merged into `main`, `Resources/Info.plist` has the new `CFBundleShortVersionString` (for example
   `1.5.0`) and `CFBundleVersion` one higher than before, and the tag is pushed:
   `git tag v1.5.0 && git push origin v1.5.0`. If the tag and Info.plist disagree, the workflow stops and publishes
   nothing
2. A try first, nothing is published. In the browser: GitHub -> Actions -> release -> Run workflow, branch `main`,
   version `v1.5.0`, "publish" off. Or in a terminal:
   `gh workflow run release -R daggerok/oh-my-bubbles-macos-disk-analyzer -f version=v1.5.0 -f publish=false`
   The run (6-7 minutes) builds, tests, signs and keeps `OhMyBubbles.zip` as an artifact of the run
3. Try that zip: download it from the run page (or `gh run download <run id>`), then
   `OH_MY_BUBBLES_ZIP=~/Downloads/OhMyBubbles.zip sh install.sh`. A zip saved by a browser carries the quarantine
   mark, so this copy may get the Gatekeeper question; the real install downloads with curl and has no such mark
4. Publish: the same with "publish" on, or
   `gh workflow run release -R daggerok/oh-my-bubbles-macos-disk-analyzer -f version=v1.5.0 -f publish=true`.
   The Releases page then has "Oh my Bubbles 1.5.0" with the zip and notes made from the merged pull requests
5. After the very first release only: take "Soon:" and "Not working yet" out of [Install](#install), the one command
   works from then on

### The release certificate

- Every release is signed with one self-signed certificate. The same certificate means the same designated
  requirement, so macOS keeps Full Disk Access after an update. It is not a paid Apple Developer ID
- `install.sh` installs only an app signed with this certificate: it holds its fingerprint (`REQUIREMENT`). A new
  certificate needs the new fingerprint there, the Release run prints it as `requirement:`
- It lives in two repo secrets, `RELEASE_CERT_P12` (the p12 in base64) and `RELEASE_CERT_PASSWORD`, and in a private
  copy of the maintainer (a password manager or the macOS Keychain). It is never committed
- It was made once with `scripts/make-release-cert.sh`, which prints the two `gh secret set` commands. The script
  refuses to make a second one over the first
- Lost the private copy, secrets still there: nothing breaks, releases keep being signed. GitHub never shows a secret
  again, so make a new private copy only by making a new certificate when you need one
- Lost both: run `scripts/make-release-cert.sh` again and set the two secrets. Users are asked for Full Disk Access
  once after updating to the first release with the new certificate; the app, its settings and its cache stay
- Leaked: worse than lost, because a program signed with it would get the Full Disk Access of Oh my Bubbles. Make a
  new certificate, replace both secrets, publish a release, and delete the old copies
- Put a saved copy back into the secrets:
  `base64 -i release-cert.p12 | gh secret set RELEASE_CERT_P12` and
  `gh secret set RELEASE_CERT_PASSWORD < release-cert.password`

License: MIT
