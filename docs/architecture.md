# Architecture

Three targets, one direction of dependencies: `OhMyBubbles` -> `BubbleScan` -> `BubbleCore`

## BubbleCore - pure rules, no AppKit, no system calls
- `Model/FileTree` the disk as flat arrays (one index per node, children are one range), `FileTree+Coding` its
  byte form for the cache, `Level` the items of one folder copied out for the UI
- `Accounting/TreeBuilder` turns directory listings into the tree: allocated size, hard links and clone groups
  counted once at the lowest id, files under 1 MiB folded into one record per folder, folders still to be read
  counted up to the root
- `Packing/CirclePacker` front-chain circle packing, `LevelLayout` at most 250 bubbles plus "smaller items",
  inside a circle (the disk) or spread over a rectangle of a given width over height (every level below),
  `LabelFit` what text fits a radius
- `Progress/ScanProgress` the percent of the status line and the rate limiter of its updates
- `Navigation/History`, `Format/ByteFormat`, `Format/PathDisplay`, `Safety/LimitedMode`

## BubbleScan - Darwin calls
- `BulkDirectoryReader` one `getattrlistbulk` call per few hundred entries, with the APFS extras. FAT32 leaves the
  allocated size out of its answer: there, and only there, one `fstatat` per file
- `ScanEngine` 8 plain threads share one stack of folders; the tree sits behind one lock; the UI asks for
  snapshots, progress and what every thread is reading
- `ScanCache` the last tree, LZFSE, in the user's Caches folder; `VolumeInfo`; `FullDiskAccess`

## OhMyBubbles - the app
- `App/AppState` the one observable state on the main actor: scan life cycle, navigation, the level on screen
- `App/LevelBuilder` tree + place + sort -> bubbles, their circles and the previews inside folders
- `Canvas/BubbleCanvasView` an AppKit view: Metal for the circles (one instanced draw call, the shader is a Swift
  string), a pool of text layers for labels, the mouse. It moves between pictures by sprite id: a new place zooms
  like a camera through the circle both pictures share, the same place morphs bubble by bubble. Opening a folder
  and going back to its parent is the splash: until `SplashTimeline.handover` the water is real metaballs, one pass
  over the window (`water_fragment`) that joins the clicked bubble and the 64 biggest children by a smooth minimum of
  their circle distance fields, so the water grows arms, drops pinch off and merge; smaller children fade in as plain
  bubbles. After the handover every drop is an ordinary bubble that grows to its size (numbers in
  `BubbleCore/Animation/SplashTimeline`, 0.7 s, played backwards on the way back; Reduce Motion gets a cross-fade).
  A selection ring eases in and out (`extra.y` of the instance). A fresher picture of the same place does not restart
  a splash. No frames are drawn while nothing moves. `--slow <factor>` stretches every move, `--freeze <part>` stops
  it at one moment (how the captures of a transition are made)
- The canvas fills the window and its picture depends on the window size only: the status line has a constant strip
  at the bottom (`WindowFit.bottomBar`), everything else (activity panel, cards, messages, later the selection tray)
  floats over the picture and never changes the size of a bubble
- `Chrome/` SwiftUI: toolbar, breadcrumb, status line and activity panel, hover card, access card, settings

## Rules
- Whatever is used twice becomes one function or one view; rules live in `BubbleCore` with a test
- Scripts and the Makefile find the repo from their own path
- Tests never leave `.build/test-fixtures`; nothing in release 0.1 can remove or change a file

## Removal (release 0.2)

- `ProtectionPolicy` (BubbleCore, pure) answers for a path and its scan flags: allowed, warning or blocked. The UI
  asks it to grey out Remove, the remover asks it again before touching anything
- `TrashPath` (pure) gives the place in the Trash: the Trash folder plus the full original path, nothing else
- `Remover` (BubbleScan) renames with `RENAME_EXCL`, so nothing in the Trash is ever overwritten; it refuses a path
  whose file id differs from the scan, a taken place in the Trash, a parent that is not writable. `--dry-run` only logs
- `RemovalLog` is `removals.jsonl` in the app's Application Support folder; undo reads from it the last batch
  that is still in the Trash and takes away only the Trash folders that removal created
- After a removal the nodes leave the tree at once (`FileTree.removing`), then the parent folder is read again by a
  second `ScanEngine` rooted there and grafted in (`FileTree.replacing`). Cmd-R in a folder is the same graft
- A graft counts clones and hard links only inside the folder it read, so a clone whose owner lives elsewhere may be
  counted a second time until the next whole-disk scan
- `make smoke` drives the real path in the app on a made-up folder with `--root`, `--trash-root` and `--demo remove`;
  with `--root` the remover refuses everything outside that folder

## Selection and keyboard (release 1.0)

- `SelectionRules` (BubbleCore, pure): a dictionary path -> in or out, kept in normal form (a rule always says the
  opposite of what it would inherit). A folder is one rule; its state is partial when any rule lies below it. Paths,
  not file ids, are the key: they need no tree lookup and survive rescans; the remover still checks the file id
- `plan` turns the rules into the exact removal list: a fully selected item goes whole, a partly selected folder
  stays and gives its selected children, read from the disk at that moment (so files the scan folded are included)
- `FreedSpace` and `FreedSpaceMeter` walk what is going away and count a clone group or a hard-linked file only when
  every copy or name goes. The tray and the first dialog show that number
- `FocusMove` (pure) picks the nearest bubble in the direction of an arrow key. The canvas draws selection and focus
  from bit flags of the shader: 4 selected, 8 partly selected, 16 focus

## Names

- The app is "Oh my Bubbles": bundle `Oh my Bubbles.app`, command `oh-my-bubbles` (`ohmybubbles` until 1.3.3), executable and SwiftPM target
  `OhMyBubbles`, bundle id `io.github.daggerok.ohmybubbles` (`AppIdentity.bundleID`)
- For its first day the app had a singular name and bundle id. The first launch under the new id moves the cache,
  the removal log and the settings over (`IdentityMigration` plans it, `IdentityMigrator` does it; these two and
  their tests are the only places that still name the old id) and asks for Full Disk Access once more, because
  macOS ties that grant to the bundle id; `make install` drops the dead entry of the old id from System Settings

## Fresh (release 1.1)

- `BubbleScan/ChangeWatcher` wraps FSEvents: folders whose own content changed, live, and with a remembered event id
  also everything that happened while the app was closed. The id is written next to the cache (`event-<volume>.txt`)
- `BubbleCore/Changes/ChangePlan` (pure) turns reported folders into steps: a folder with at most 5000 files is read
  again in full, of a bigger one only its own list is read (`shallow`): the scan skips the folders the picture already
  has and they keep their content. A folder macOS merged many events into (`MustScanSubDirs`: read it with everything
  below) is read in full whatever its size. Noise (temporary folders, the app's own files) is left out. Too many steps and a
  full scan is the faster answer
- `FileTree.graft` puts a folder read again into the tree in place (new records at the end, old ones unreachable);
  a round of rescans works on a tree of its own (`TreeBox`) and shows it once. `compacted()` drops the leftovers when
  the cache is written: after a loud round at once, during quiet rounds every five minutes, and on quit
- Quiet rounds run every 10 s while the window can be seen and nothing else is going on: no spinner, no panel
- `FileTree.search` finds names below a folder; the list panel and the search panel float over the canvas
- A folder of its own (argument, Scan Folder, drop) is one more copy of the app started on that folder
- `BubbleCore/L10n`: `tr("English text")`, English is the key. The tables are `Resources/en.lproj/Localizable.strings`
  and `Resources/ru.lproj/Localizable.strings`, read once at launch (`Localization.load`). A test reads every `tr("...")`
  and `trn("...")` of the sources and wants a line with the same `%@` and `%lld` in both tables, and no line without a use
- Counts go through `trn(key, count)`: the table holds `key|one` and `key|other` in English, `key|one`, `key|few` and
  `key|many` in Russian (`Strings.plural` is the rule table)
- The language changes while the app runs: `tr` reads it through Observation, so every view that shows a text draws
  again; `AppState.language` also draws the canvas again. English is the default
- `BubbleCore/Colors`: `BubbleScheme` holds the five color schemes with a light and a dark set, `LabelInk` picks dark
  or light text by WCAG contrast; a test wants 4.5 or better for every color of every scheme
- Settings (`Chrome/SettingsView.swift`) are four groups, kept by `Preferences` in the user defaults of the bundle id;
  a check of the app (`--demo`, `--smoke`) keeps none of its changes

## Suggest (release 1.2)

- `BubbleCore/Suggest`: `SuggestionFinder.find(in:context:)` is the rule table, pure (a scanned tree, the home folder,
  the time, the running apps and the names removed before in; the list out). `SuggestionCatalog` holds the plain
  words of every kind next to the rules: title, reason, cost and the technical name; a test wants all four for each
- Tiers: safe, if needed, usual (learned from the removal log: a name removed twice and not put back), check first.
  "Never" is not a tier of the list: `ProtectedKind` names every place the app refuses, each with a plain and a
  technical line, and `ProtectionPolicy` returns `.blocked(kind)`
- The cache of a running app is never offered (`SuggestionFinder.isRunning`); what lies inside another suggestion is
  not listed twice; sizes come from the tree, so clones and hard links count once
- The app side (`App/Suggest.swift`) runs the rules off the main thread after every scan and round of changes. The
  panel (`Chrome/SuggestViews.swift`) floats over the canvas; a check box only calls `selection.set`, removal goes the
  usual way through both confirmations

## Duplicates (release 1.3)

- `BubbleCore/Duplicates`: `DuplicateFinder.candidates` takes regular files of 1 MB or more from the scanned tree and
  groups them by content size; `refine` splits a group by a hash; `DuplicateGroup` knows its storages (hard links and
  clones of one another count once), what it frees, and which copy stays under a `KeepRule`; `HashCache` knows a file
  by id, size and time
- `BubbleScan/DuplicateScanner`: same size -> SHA-256 of the first and last 64 KB -> SHA-256 of the whole file
  (CryptoKit, read in 1 MB pieces, files on one storage are read once), by one reader at the lowest priority for processor and disk,
  stoppable at any file; hashes are kept in `hashes-<volume>.json` of the cache folder
- `CloneMerger.replace(copy:withCloneOf:)`: byte compare, `clonefile` next to the copy, the copy's own metadata, then
  one atomic `rename`
- The app side (`App/Duplicates.swift`) runs the search after a loud scan and at most every ten minutes during quiet
  rounds, and pauses it when a scan or a removal starts. The panel and the chip float over the canvas; "Select the
  others" only calls `selection.set`; twins get mark bit 32 in the bubble shader (a second thin edge)

## Stable picture and status line (1.3.1)

- `LevelLayout.make(anchors:)` keeps a level still while a scan fills it in: `settle` starts every circle where it is
  on screen, gives it its new radius, pushes overlapping pairs apart (the smaller gives way more), keeps all inside
  the canvas rectangle and shrinks the radii by the worst overlap left. When too much is new it returns nil and the
  level is packed from scratch; `AppState.rebuild` lets that happen at most once a second, always animated
- The camera moves only on navigation; a tick of the scan never recenters
- The bottom line is an overlay of a fixed strip, so no text of it can widen the window layout (a long path used to
  make the canvas wider than the window: the picture was cut at the sides and jumped with every path). The path
  truncates in the middle, the numbers have a fixed size
- `ScanRound` adds up the folders of one round of rescans (Cmd-R, the quiet rounds), so items, bytes and seconds
  never fall back to zero; `StopRing` draws `ScanRound.fraction` and spins while it is unknown
- `UnreadableFolders` splits what could not be read: `system` (outside the home folder, /Users, /Volumes,
  /Applications, /opt and /usr/local: only macOS reads it, normal) and `yours` (a real problem). Only `yours` is
  counted in the status line; `UnreadableList` shows every entry grouped by parent

## Resources of the app itself (1.3.2, R24 and R25)

- `ProcessUsage.now()` reads the app's own memory (phys_footprint), processor time, threads, disk reads and energy
  from `proc_pid_rusage` and `proc_pidinfo`; `SystemLoad` reads how busy all cores are. No rights needed
- `ResourcePolicy.plan` (pure, tested) turns those numbers, the memory limit, the memory pressure and heat of the
  Mac, Low Power Mode and "a window can be seen" into a plan: scanner threads, may the duplicate search run, drop
  lists, stop the work, and the reason for the status line
- `AppState.checkResources` (Resources.swift) runs once a second and on every memory pressure event of macOS and
  follows the plan: `ScanEngine.allow(threads:)`, `pauseDuplicates`, `shedCaches`, `stopWork(for:)`, no frames while
  nobody looks (`BubbleCanvasView.nobodyLooks`)
- Scanner threads run at utility priority, half of the fast cores by default; a number from Settings is capped at
  the fast cores. The duplicate search: 2 readers at background priority, one reused buffer per file
- Stop and Quit: `ScanEngine.cancel` is seen between the pieces of a big folder; `stopEverythingForQuit` cancels
  the scan, the search and the follow and writes nothing
- `FileTree.graft` leftovers: `ResourcePolicy.compactionDue` tidies the tree at the end of a round
- Checks: `make memcheck`; `--quit-after <s>`, `--memory-limit-mb <n>`, `--demo usage --out <path>` (the readout
  drawn into files without a screen)

## Quiet and light (1.3.3, R27 and R29 to R37)

- The first bubble and a level share one frame: `LevelLayout.rootRadius(aspect:)` is the biggest circle of the
  rectangle a level spreads over, the view keeps one margin of 14 points for both, the ring of the disk grows with it
- Floating panels share one background, `floatingPanel()` in `Chrome/FloatingPanel.swift`: the color of
  `PanelGlass.base` at `PanelGlass.opacity` (0.78), a plain color and not a material, so it looks the same over the
  Metal canvas and in the offscreen pictures. `ColorSchemeTests` holds the text contrast over every bubble color,
  black and white; `--demo usage --out <path>` also draws `<path>-glass-light.png` and `-glass-dark.png`
- A whole-disk scan starts by itself only without a picture or with "Refresh the picture automatically" on:
  `ChangePlan.overflow` decides, `AppState.scanOrKeep(why:)` follows it and prints the reason to stderr. The four
  places that used to call `rescanAll` on their own go through it: no usable history at launch, the catch-up after
  a launch (more than 20 000 changed folders, dropped events, no end of the history in 20 s), dropped events while
  running, more than 3 000 folders to read again. A change of the top folder reads only its own list
- A picture that missed changes is `pictureIsOld`: the status line says so and its file system event is not moved
  forward, so the next launch still knows
- The folders changed while the app was closed are read as a quiet round (no "refreshing...")
- Duplicate search: one reader thread at background priority with `IOPOL_THROTTLE` for the disk, `WorkPace` rests
  after every file and every piece to stay at a quarter of a core (`ResourcePolicy.pause`), an autorelease pool per
  file, hex without Foundation. `learned` hands the hash cache over also when a search is stopped, the app keeps it
  for the launch (`hashMemory`) and writes it to the cache folder, so a paused search goes on instead of starting over.
  A busy Mac no longer pauses it
- The meter: CPU is the average of the last three seconds, the text changes every other second
- Unreadable folders are told apart by owner (`lstat`, `st_uid`): `UnreadableFolders.kind(of:owner:me:home:)` gives
  yours, another user, an admin tool or macOS; only yours is counted in the status line
- Keys: `FocusMove.step` (Up and Down in the order of the sort, the ends hold, Tab goes around),
  `FocusMove.returning` (back in a level the ring or the remembered place is the folder that was left),
  `History.up(to:)` (leaving a folder upward is a step back, forward returns into it)
- Settings is a `TabView` of grouped forms with one fixed size; going inside a folder takes
  `SplashTimeline.duration(entering: true)`, a little less than going back

## A path after the command and the Removed items tab (1.4, R26 and R28)

- `LaunchTarget.resolve` (BubbleCore) turns the typed path into a folder, a file or "not there"; `LaunchOptions`
  follows links and sets `root` with `startsAtRoot`, `rootFile` or `badArgument`. The first bubble of a folder or a
  file is drawn by the same code as the disk bubble, the ring is the share of the disk
- The launcher makes the path absolute (the app starts in `/`) and hands it over as one word, `--open=<path>`.
  AppKit reads the arguments in pairs and takes a word left without a pair for a document to open: then no window
  comes up. Any new option with a value must keep that in mind; `--report-start` prints the first picture as JSON
  and quits (smoke uses it)
- `RemovalLog.removedItems` reads `removals.jsonl` into the list with a place for each item (in the Trash, put back,
  deleted, partly deleted, gone); a line of kind `purged` marks what the tab deleted from the Trash.
  `Remover.putBack`, `purge`, `emptyTrash`, `trashSize` and `trashRoots`; `isInTrash` is the one gate of both
  deletions: nothing outside a Trash folder can be deleted by them, also not through a changed log line
- `TwoQuestions` is the shared pair of alerts for Settings; `--demo removed` with `--root` and `--trash-root` draws
  the tab on a made-up folder
