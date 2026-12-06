import BubbleCore
import BubbleScan
import SwiftUI

struct ContentView: View {
    @Bindable var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // the canvas fills the whole window and its picture depends on the window size only (owner report R19):
        // the status line has a fixed strip at the bottom, every panel and message floats over the canvas
        ZStack(alignment: .bottom) {
            ZStack(alignment: .topLeading) {
                BubbleCanvas(view: state.canvas)
                if let hover = state.hover, state.card == .none {
                    HoverCard(hover: hover, limited: state.limited, duplicates: state.duplicateBytes(of: hover.item))
                        .modifier(NearPointer(point: hover.point))
                        .allowsHitTesting(false)
                        .id(hover.item.id)
                        .transition(.opacity.animation(.easeIn(duration: 0.12).delay(0.15)))
                }
                if let pinned = state.pinned, state.card == .none {
                    HoverCard(hover: pinned, limited: state.limited, state: state, duplicates: state.duplicateBytes(of: pinned.item))
                        .modifier(NearPointer(point: pinned.point))
                        .id(pinned.item.id)
                }
                if let toast = state.toast {
                    ToastView(state: state, toast: toast)
                        .padding(.bottom, WindowFit.bottomBar + 14 + (state.selection.isEmpty ? 0 : 44))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                }
                if state.card != .none {
                    // at the bottom, so the disk bubble with used and available stays readable above it
                    AccessCard(state: state)
                        .padding(.bottom, WindowFit.bottomBar + 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                if state.showsList, state.location != .disk, state.card == .none {
                    ListPanel(state: state)
                        .padding(.top, 8)
                        .padding(.trailing, 10)
                        .padding(.bottom, WindowFit.bottomBar + 10 + (state.selection.isEmpty ? 0 : 44))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if state.showsSuggestions, state.card == .none {
                    SuggestionsPanel(state: state)
                        .padding(.top, 8)
                        .padding(.leading, 10)
                        .padding(.bottom, WindowFit.bottomBar + 10 + (state.selection.isEmpty ? 0 : 44))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                if state.showsDuplicates, state.card == .none {
                    DuplicatesPanel(state: state)
                        .padding(.top, 8)
                        .padding(.leading, 10)
                        .padding(.bottom, WindowFit.bottomBar + 10 + (state.selection.isEmpty ? 0 : 44))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                if state.showsSearch {
                    SearchPanel(state: state)
                        .padding(.top, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if !state.hasMetal {
                    Text(tr("This Mac has no Metal device, the bubbles cannot be drawn"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            VStack(spacing: 0) {
                if state.showsActivity, state.scanningLoud || state.justFinished {
                    ActivityPanel(state: state)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if !state.selection.isEmpty {
                    // floats over the picture like every other panel: the bubbles keep their size
                    SelectionTray(state: state)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                Divider()
                // drawn over a strip of fixed size: whatever the line says, it can never make the window layout
                // wider than the window (that used to push the canvas out of sight on both sides)
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .overlay { BottomBar(state: state) }
                    .clipped()
                    .background(.bar)
            }
            .animation(.easeOut(duration: 0.2), value: state.showsActivity && (state.scanningLoud || state.justFinished))
            .animation(.easeOut(duration: 0.2), value: state.selection.isEmpty)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { state.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!state.canGoBack)
                    .help(tr("Back (Cmd-[)"))
                Button { state.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!state.canGoForward)
                    .help(tr("Forward (Cmd-])"))
            }
            ToolbarItem(placement: .principal) {
                Breadcrumb(state: state)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if let volume = state.volume { CapacityGauge(volume: volume) }
                if state.options.dryRun {
                    Text(tr("Dry run")).font(.callout.bold()).foregroundStyle(.orange)
                        .help(tr("Started with --dry-run: removals are only written to the log, nothing is touched"))
                }
                if state.limited {
                    Button { state.askForAccessAgain() } label: { Image(systemName: "lock.fill") }
                        .help(tr("Limited scan: protected folders are locked. Click to give Full Disk Access"))
                }
                Menu {
                    Picker(tr("Sort"), selection: $state.sort) {
                        ForEach(SortMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .help(tr("Who sits in the middle"))
                if state.showsDuplicateChip || state.showsDuplicates { DuplicateChip(state: state) }
                Button { state.toggleSuggestions() } label: { Image(systemName: "sparkles") }
                    .help(tr("What could be removed, in plain words (Cmd-Option-S)"))
                Button { state.toggleSearch() } label: { Image(systemName: "magnifyingglass") }
                    .help(tr("Find by name in this folder (Cmd-F)"))
                Button { state.showsList.toggle() } label: { Image(systemName: "list.bullet") }
                    .help(tr("The folder as a list (Cmd-Option-L)"))
                Button { state.rescan() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(state.card != .none)
                    .help(state.location.path.isEmpty ? tr("Scan the disk again (Cmd-R)") : tr("Read this folder again (Cmd-R)"))
            }
        }
        .sheet(item: $state.removal) { request in
            // the same request moves from dialog 1 to dialog 2
            RemovalSheet(state: state, request: state.removal ?? request)
        }
        .animation(.easeOut(duration: 0.15), value: state.toast)
        .animation(.easeOut(duration: 0.2), value: state.showsList)
        .animation(.easeOut(duration: 0.15), value: state.showsSearch)
        .animation(.easeOut(duration: 0.2), value: state.showsSuggestions)
        .animation(.easeOut(duration: 0.2), value: state.showsDuplicates)
        .dropDestination(for: URL.self) { urls, _ in
            // a folder dropped on the window opens as bubbles in a window of its own
            let folders = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            for folder in folders.prefix(3) { state.openFolder(folder.path(percentEncoded: false)) }
            return !folders.isEmpty
        }
        .task {
            state.start()
            // a check of the Settings window: it opens by itself
            if state.options.demo == "settings" { openSettings() }
        }
    }
}

/// Puts the hover card next to the pointer and keeps it inside the canvas
private struct NearPointer: ViewModifier {
    let point: CGPoint
    @State private var size = CGSize(width: 300, height: 120)

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let x = point.x + 18 + size.width > proxy.size.width ? point.x - 18 - size.width : point.x + 18
            let y = min(max(point.y + 14, 8), max(proxy.size.height - size.height - 8, 8))
            content
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: max(x, 8), y: y)
        }
    }
}

struct Breadcrumb: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 2) {
            Button { state.go(to: .disk) } label: { Image(systemName: "internaldrive") }
                .buttonStyle(.plain)
                .foregroundStyle(state.location == .disk ? .primary : .secondary)
                .help(tr("The whole disk"))
            let crumbs = state.crumbs
            // long paths collapse in the middle
            let visible = crumbs.count > 6 ? Array(crumbs.prefix(2)) + [("...", crumbs[crumbs.count - 4].location)] + Array(crumbs.suffix(3)) : crumbs
            ForEach(Array(visible.enumerated()), id: \.offset) { index, crumb in
                Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary)
                Button(crumb.title) { state.go(to: crumb.location) }
                    .buttonStyle(.plain)
                    .fontWeight(index == visible.count - 1 ? .semibold : .regular)
                    .foregroundStyle(index == visible.count - 1 ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 180)
                    .fixedSize()
            }
            if crumbs.isEmpty {
                Text(state.rootName).fontWeight(.semibold).padding(.leading, 6)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct CapacityGauge: View {
    let volume: VolumeInfo

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: ByteFormat.fraction(volume.used, of: volume.total))
                .frame(width: 70)
            Text(tr("%@ available", ByteFormat.string(volume.available)))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .help(tr("%@ used of %@. %@ available: %@ free now, %@ purgeable", ByteFormat.string(volume.used), ByteFormat.string(volume.total), ByteFormat.string(volume.available), ByteFormat.string(volume.freeNow), ByteFormat.string(volume.purgeable)))
    }
}

struct BottomBar: View {
    @Bindable var state: AppState
    @State private var showsUnreadable = false

    var body: some View {
        HStack(spacing: 8) {
            if state.scanningLoud { StopRing(state: state) }
            // the status line: what is happening right now. A click opens the panel with every scanner thread.
            // Fixed parts are never cut: only the folder paths give way, in their middle
            Button {
                state.showsActivity.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text(status).foregroundStyle(.secondary).lineLimit(1).fixedSize().layoutPriority(3)
                    if state.scanningLoud {
                        if let again = state.scope {
                            Text(state.shortPath(PathDisplay.join(state.rootPath, again)))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .layoutPriority(1)
                        }
                        Text(state.progressText).foregroundStyle(.secondary).lineLimit(1).fixedSize().layoutPriority(3)
                        Text(state.currentFolder)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 240, alignment: .leading)
                        Image(systemName: state.showsActivity ? "chevron.down" : "chevron.up").foregroundStyle(.tertiary).layoutPriority(3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.scanningLoud ? tr("Show what every scanner thread is reading") : "")
            if state.unreadableNow > 0 {
                Button(trn("%lld folders could not be read", state.unreadableNow)) { showsUnreadable = true }
                    .buttonStyle(.link)
                    .fixedSize()
                    .layoutPriority(3)
            } else if state.unreadableSystem > 0, !state.scanningLoud {
                Button { showsUnreadable = true } label: { Image(systemName: "lock.shield") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .help(tr("Folders only macOS or their owners can read. This is normal"))
                    .accessibilityLabel(tr("Folders only macOS or their owners can read. This is normal"))
            }
            if let reason = state.holdReason, state.stoppedFor == nil {
                // why the scan or the search goes slower than it could
                Text(state.shortText(for: reason)).foregroundStyle(.orange).lineLimit(1).fixedSize().layoutPriority(3)
                    .help(state.text(for: reason, stopped: false))
            }
            Spacer(minLength: 4)
            if state.location != .disk {
                Text(summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head).layoutPriority(2)
            }
            if state.showsUsage || state.memoryLevel != .fine { UsageChip(state: state).layoutPriority(3) }
        }
        .popover(isPresented: $showsUnreadable, arrowEdge: .top) { UnreadableList(state: state) }
        // the check of this list by a picture: `--demo unreadable` opens it when the scan ends
        .onChange(of: state.scanning) { _, scanning in if !scanning, state.options.demo == "unreadable" { showsUnreadable = true } }
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 30)
    }

    private var status: String {
        if state.card != .none { return tr("Waiting for your answer") }
        if let reason = state.stoppedFor, !state.scanningLoud { return state.text(for: reason, stopped: true) }
        if state.catchingUp, let scanned = state.scannedAt { return tr("Showing scan from %@ · checking what changed...", ago(scanned)) }
        if state.scanningLoud, state.scope != nil { return tr("Reading again:") }
        if state.scanningLoud {
            if let scanned = state.scannedAt { return tr("Showing scan from %@ · refreshing...", ago(scanned)) }
            return tr("Scanning...")
        }
        if state.stopped {
            if let scanned = state.scannedAt { return tr("Refresh stopped · showing scan from %@", ago(scanned)) }
            return tr("Scan stopped · the picture is partial")
        }
        if let looking = state.duplicateProgress, looking.total > 0 { return tr("Looking for duplicates: %lld of %lld files", looking.done, looking.total) }
        if state.justFinished { return tr("Up to date") }
        if state.pictureIsOld, let scanned = state.scannedAt { return tr("Scanned %@ · not refreshed since - Cmd-Shift-R scans again", ago(scanned)) }
        if state.isLive, state.cached != nil { return tr("Up to date · changes on the disk show by themselves") }
        if let scanned = state.scannedAt { return tr("Scanned %@", ago(scanned)) }
        return ""
    }

    private var summary: String {
        let folder = state.level.folder
        let name = folder.id == LevelItem.rootID ? state.rootName : folder.name
        return tr("%@ · %@ · %@ files", name, ByteFormat.string(folder.size), Int(folder.items).formatted(.number.notation(.compactName)))
    }

    private func ago(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return tr("just now") }
        if seconds < 3600 { return tr("%lld min ago", seconds / 60) }
        if seconds < 86400 { return tr("%lld h ago", seconds / 3600) }
        return tr("%lld d ago", seconds / 86400)
    }
}

/// What every scanner thread is reading right now, plus the counters. Opened by a click on the status line,
/// shown only while a scan runs and for 3 seconds after it
struct ActivityPanel: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 16) {
                Fact(name: tr("Folders read"), value: state.progress.directories.formatted())
                Fact(name: tr("Files read"), value: state.progress.files.formatted())
                Fact(name: tr("Folders waiting"), value: state.activity.waiting.formatted())
                Fact(name: tr("Unreadable"), value: state.progress.unreadable.formatted())
                Spacer()
            }
            // what the app itself takes while it reads
            UsageRow(state: state).padding(.bottom, 3)
            ForEach(Array(state.activity.reading.enumerated()), id: \.offset) { index, path in
                HStack(spacing: 8) {
                    Text("\(index + 1)").foregroundStyle(.tertiary).frame(width: 18, alignment: .trailing)
                    Text(path.isEmpty ? tr("waiting") : state.shortPath(path))
                        .foregroundStyle(path.isEmpty ? .tertiary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if state.activity.reading.isEmpty {
                Text(state.stopped ? tr("Stopped") : tr("Done")).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }
}
