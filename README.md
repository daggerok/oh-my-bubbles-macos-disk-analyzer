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

## Status

Early scaffold: the window shows the disk bubble with used and available space. Coming next, release by release:

| Release | What you get |
|---|---|
| 0.1 Look | scan of the disk, bubbles for folders and files, drill down, back and forward, sizes that tell the truth about clones and sparse files, one-time Full Disk Access |
| 0.2 Remove | remove one item, to the Trash by default, always two confirmations, undo |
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
```

- Swift 6, Swift Package Manager only, no Xcode project and no third-party packages
- `Sources/BubbleCore` pure logic with the tests, `Sources/BubbleScan` system calls, `Sources/OhMyBubble` the app
- Signing with a stable identity keeps the Full Disk Access grant across rebuilds; an ad-hoc signature would lose it
  on every build

License: MIT
