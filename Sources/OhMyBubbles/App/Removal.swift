import AppKit
import BubbleCore
import BubbleScan

/// A removal on its way through the two dialogs
struct RemovalRequest: Identifiable {
    let id = UUID()
    /// What will be removed, biggest first
    var items: [RemovalItem]
    /// Asked for but never removed, with the reason
    var blocked: [(path: String, reason: String)] = []
    var warnings: [String] = []
    /// 1 "Do you want to remove", 2 "Are you sure?"
    var step = 1
    /// Found right before dialog 2: path -> why this one stays
    var refusals: [String: String] = [:]
    /// Made from the selection: a finished removal clears it
    var fromSelection = false

    var going: [RemovalItem] { items.filter { refusals[$0.path] == nil } }
    var size: Int64 { going.reduce(0) { $0 + $1.size } }
}

/// The message after a removal or an undo: one fact per line
struct Toast: Equatable {
    var lines: [String]
    var failures: [String] = []
    var offersUndo = false
}

extension AppState {
    func protection(of item: LevelItem) -> Protection {
        guard let path = friendlyPath(of: item) else { return .blocked(.notSingle) }
        return remover.policy.verdict(path: path, flags: item.flags)
    }

    private func removalItem(_ item: LevelItem) -> RemovalItem? {
        guard let path = friendlyPath(of: item) else { return nil }
        return RemovalItem(path: path, fileID: item.id, size: item.size, flags: item.flags)
    }

    /// Cmd-Delete: the selection when there is one, else the focused bubble, the open card or the pointer
    func removeCurrent() {
        if !selection.isEmpty { removeSelection() } else if let item = currentItem { requestRemoval(of: [item]) }
    }

    func requestRemoval(of levelItems: [LevelItem]) {
        requestRemoval(levelItems.compactMap(removalItem))
    }

    /// Opens dialog 1. Blocked items are listed there and never reach the remover
    func requestRemoval(_ candidates: [RemovalItem], fromSelection: Bool = false) {
        guard removal == nil, !candidates.isEmpty else { return }
        unpin()
        var request = RemovalRequest(items: [])
        request.fromSelection = fromSelection
        for item in candidates.sorted(by: { $0.size > $1.size }) {
            switch remover.policy.verdict(path: item.path, flags: item.flags) {
            case .blocked(let kind): request.blocked.append((item.path, kind.plain))
            case .warning(let text):
                if !request.warnings.contains(text) { request.warnings.append(text) }
                request.items.append(item)
            case .allowed: request.items.append(item)
            }
        }
        removal = request
        // what the removal really frees: walked on disk while the first dialog is read
        removalMeasure = nil
        let id = request.id
        let paths = request.items.map(\.path)
        Task {
            let measured = await Task.detached { FreedSpaceMeter.measure(paths) }.value
            if removal?.id == id { removalMeasure = measured }
        }
    }

    func cancelRemoval() { removal = nil }

    /// "Yes, I want to remove": every path is checked on disk, then dialog 2 says what will really happen
    func confirmFirst() {
        guard var request = removal, request.step == 1 else { return }
        let mode: RemovalMode = permanent ? .permanent : .trash
        for item in request.items {
            if let reason = remover.refusal(for: item, mode: mode) { request.refusals[item.path] = reason }
        }
        request.step = 2
        removal = request
    }

    /// "Yes, I'm sure"
    func confirmSecond() {
        guard let request = removal, request.step == 2 else { return }
        removal = nil
        let items = request.going
        guard !items.isEmpty else { return }
        let mode: RemovalMode = permanent ? .permanent : .trash
        let remover = remover
        let root = rootPath
        let freeBefore = Self.freeBytes(at: root)
        Task {
            pauseDuplicates()
            let outcomes = await Task.detached { remover.remove(items, mode: mode) }.value
            let done = outcomes.filter { $0.error == nil }
            let partly = outcomes.filter(\.partial)
            let logError = outcomes.compactMap(\.logError).first
            let size = done.reduce(0) { $0 + $1.size }
            var toast = Toast(lines: [], failures: failures(of: outcomes))
            let count = title(of: done)
            if done.isEmpty {
                if partly.isEmpty { toast.lines = [tr("Nothing was removed")] }
            } else if remover.dryRun {
                toast.lines = [
                    mode == .trash
                        ? tr("Dry run: %@ would be moved to the Trash (%@), nothing was touched", count, ByteFormat.string(size))
                        : tr("Dry run: %@ would be deleted permanently (%@), nothing was touched", count, ByteFormat.string(size)),
                ]
                if logError == nil { toast.lines.append(tr("Written to removals.jsonl in %@", shortPath(remover.log.folder))) }
            } else if mode == .trash {
                toast.lines = [tr("Moved %@ to the Trash · %@ will be freed when you empty it", count, ByteFormat.string(size))]
                if let place = done[0].trash, done.count == 1 { toast.lines.append(tr("Now at %@", shortPath(place))) }
                toast.offersUndo = logError == nil
            } else {
                let measured = Self.freeBytes(at: root) - freeBefore
                toast.lines = [tr("Deleted %@ · %@ freed", count, measured > 0 ? ByteFormat.string(measured) : tr("about %@", ByteFormat.string(size)))]
            }
            if !partly.isEmpty {
                let gone = ByteFormat.string(partly.reduce(0) { $0 + $1.size })
                toast.lines.append(tr("Partly deleted %@ (about %@), the rest is still at its place", title(of: partly), gone))
            }
            show(toast)
            guard !remover.dryRun, !done.isEmpty || !partly.isEmpty else { return }
            canUndo = remover.canUndo
            if request.fromSelection { selection.clear() }
            await forget(done.map(\.path), changed: partly.map(\.path))
        }
    }

    /// Cmd-Z: the last removal to the Trash goes back where it was
    func undo() {
        guard canUndo, removal == nil else { return }
        let remover = remover
        Task {
            let outcomes = await Task.detached { remover.undoLast() }.value
            let done = outcomes.filter { $0.error == nil }
            var toast = Toast(lines: [], failures: failures(of: outcomes))
            toast.lines = [done.isEmpty ? tr("Nothing was put back") : done.count == 1 ? tr("Put back \"%@\"", name(done[0].path)) : trn("Put back %lld items", done.count)]
            show(toast)
            canUndo = remover.canUndo
            rescanFolders(done.compactMap { treePath(of: ProtectionPolicy.parent(of: $0.path)) })
        }
    }

    func show(_ toast: Toast) {
        self.toast = toast
        toastRun += 1
        let run = toastRun
        guard toast.failures.isEmpty else { return }
        Task {
            // failures stay until closed, good news leaves by itself
            try? await Task.sleep(for: .seconds(toast.offersUndo ? 12 : 7))
            if run == toastRun { self.toast = nil }
        }
    }

    /// What went wrong, one line each: the log first, it concerns every item
    private func failures(of outcomes: [RemovalOutcome]) -> [String] {
        outcomes.compactMap(\.logError).prefix(1)
            + outcomes.compactMap { outcome in outcome.error.map { tr("%@: %@", name(outcome.path), $0) } }
    }

    private func title(of outcomes: [RemovalOutcome]) -> String {
        outcomes.count == 1 ? "\"\(name(outcomes[0].path))\"" : trn("%lld items", outcomes.count)
    }

    /// The removed items leave the picture at once, then their parent folders are read again. `changed` lost only a
    /// part: they stay in the picture and are read again with their parents
    private func forget(_ paths: [String], changed: [String]) async {
        let components = paths.compactMap(treePath)
        if let base = cached, !components.isEmpty {
            let tree = await Task.detached { () -> FileTree in
                var nodes: Set<UInt32> = []
                for path in components {
                    let found = base.resolve(path)
                    if found.matched == path.count { nodes.insert(found.node) }
                }
                return base.removing(nodes)
            }.value
            show(tree)
        }
        let parts = changed.compactMap(treePath)
        // the parts by themselves too: of the top folder only the list may be read
        rescanFolders((components + parts).map { Array($0.dropLast()) } + parts)
    }

    private func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }

    static func freeBytes(at path: String) -> Int64 {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return 0 }
        return Int64(info.f_bfree) * Int64(info.f_bsize)
    }

    // MARK: actions on one bubble

    func showInFinder(_ item: LevelItem) {
        guard let path = friendlyPath(of: item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    func copyPath(_ item: LevelItem) {
        guard let path = friendlyPath(of: item) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    /// Right click on a bubble
    func showMenu(_ index: Int?, event: NSEvent) {
        guard let index, index < level.items.count, case .folder = history.current else { return }
        let item = level.items[index]
        guard item.isReal else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, enabled: Bool = true, _ run: @escaping @MainActor () -> Void) {
            let action = MenuAction(run)
            let entry = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
            entry.target = action
            entry.representedObject = action
            entry.isEnabled = enabled
            menu.addItem(entry)
        }
        if item.canOpen { add(item.isPackage ? tr("Show Package Contents") : tr("Open")) { [weak self] in self?.open(item) } }
        add(tr("Show in Finder")) { [weak self] in self?.showInFinder(item) }
        add(tr("Copy Path")) { [weak self] in self?.copyPath(item) }
        menu.addItem(.separator())
        let verdict = protection(of: item)
        let chosen = selectionState(of: item) == .selected
        add(chosen ? tr("Deselect") : tr("Select"), enabled: chosen || !verdict.isBlocked) { [weak self] in self?.toggleSelection(item) }
        add(tr("Remove..."), enabled: !verdict.isBlocked) { [weak self] in self?.requestRemoval(of: [item]) }
        if case .blocked(let kind) = verdict { add(kind.plain, enabled: false) {} }
        NSMenu.popUpContextMenu(menu, with: event, for: canvas)
    }

    /// `--demo <what>` with `--root`: opens one piece of the removal UI for the biggest bubble, as a dry run
    func runDemo() {
        onSmokeReady = nil
        go(to: .folder(path: options.path, skip: 0))
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard let item = level.items.first(where: \.isReal) else { return }
            switch options.demo {
            case "zoom":
                // into the biggest folder, back out, then another sort: the three kinds of transition
                if let folder = level.items.first(where: { $0.canOpen }) { open(folder) }
                try? await Task.sleep(for: .seconds(1.2 * options.slow))
                goBack()
                try? await Task.sleep(for: .seconds(1.2 * options.slow))
                sort = .name
            case "open":
                // into the biggest folder and stay there (with `--freeze`: one moment of the way in)
                if let folder = level.items.first(where: { $0.canOpen }) { open(folder) }
            case "back":
                if let folder = level.items.first(where: { $0.canOpen }) { open(folder) }
                let hold = canvas.freeze
                canvas.freeze = nil
                try? await Task.sleep(for: .seconds(1.2 * options.slow))
                canvas.freeze = hold
                goBack()
            case "search":
                showsSearch = true
                searchText = "main"
            case "settings": break // the window opens in ContentView
            case "usage": drawUsagePicture()
            case "removed": drawRemovedPicture()
            case "duplicates":
                findDuplicates(force: true)
                try? await Task.sleep(for: .seconds(2))
                showsDuplicates = true
                if let first = duplicates.first { selectOthers(of: first) }
            case "suggest":
                findSuggestions()
                try? await Task.sleep(for: .seconds(1))
                toggleSuggestions()
                if let first = suggestions.first(where: { $0.blocked == nil }) { check(first, true) }
            case "language":
                // a check of the live switch: the other language and color scheme for a few seconds, then back
                let (was, colors) = (language, scheme)
                showsList = true
                try? await Task.sleep(for: .seconds(2))
                language = was == .english ? .russian : .english
                scheme = .forest
                try? await Task.sleep(for: .seconds(7))
                language = was
                scheme = colors
            case "live": break // only keeps following the disk on while the window is covered (checks of live updates)
            case "panel":
                showsActivity = true
                justFinished = true
            case "fit": WindowFit.fit(canvas)
            case "info": pin(item, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY))
            case "dialog1": requestRemoval(of: level.items.filter(\.isReal))
            case "dialog2":
                requestRemoval(of: level.items.filter(\.isReal))
                confirmFirst()
            case "toast":
                requestRemoval(of: [item])
                confirmFirst()
                confirmSecond()
            case "select", "select-remove":
                // the second biggest folder without its first child, plus the smallest file of the level
                @MainActor func info(_ path: [String]) -> SelectionRules.Info {
                    readTree { tree in
                        let found = tree.resolve(path)
                        let item = tree.item(found.node)
                        return SelectionRules.Info(size: item.size, fileID: item.id, flags: item.flags)
                    } ?? SelectionRules.Info(size: 0)
                }
                let folders = level.items.filter { $0.isDirectory && $0.isReal }
                guard let folder = folders.dropFirst().first ?? folders.first,
                    let inner = readTree({ tree in tree.level(of: tree.resolve([folder.name]).node).first { $0.isDirectory }?.name }) ?? nil,
                    let file = level.items.last(where: { !$0.isDirectory && $0.isReal })
                else { exit(3) }
                selection.set([folder.name], included: true, info: info([folder.name]))
                selection.set([folder.name, inner], included: false, info: info([folder.name, inner]))
                // a small file is not a record of the tree (those are folded per folder): its numbers come from the bubble
                selection.set([file.name], included: true, info: SelectionRules.Info(size: file.size, fileID: file.id, flags: file.flags))
                selectionChanged()
                setFocus(level.items.first?.id)
                guard options.demo == "select-remove" else { break }
                guard options.trashRoot != nil, !remover.dryRun else { exit(2) }
                @MainActor func picture() -> [String: Any] {
                    ["names": level.items.map(\.name), "total": level.folder.size, "failures": toast?.failures ?? []]
                }
                try? await Task.sleep(for: .seconds(1))
                var report: [String: Any] = [
                    "selected": selection.total, "picks": selection.roots.count, "willFree": willFree ?? -1,
                    "partial": selection.state(of: [folder.name]) == .partial, "before": picture(),
                ]
                removeSelection()
                report["asked"] = removal?.items.map { $0.path.split(separator: "/").suffix(2).joined(separator: "/") } ?? []
                confirmFirst()
                confirmSecond()
                try? await Task.sleep(for: .seconds(2))
                report["afterRemove"] = picture()
                report["selectionLeft"] = selection.roots.count
                report["keptOnDisk"] = FileManager.default.fileExists(atPath: PathDisplay.join(rootPath, [folder.name, inner]))
                undo()
                try? await Task.sleep(for: .seconds(2))
                report["afterUndo"] = picture()
                let data = (try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])) ?? Data()
                print(String(decoding: data, as: UTF8.self))
                fflush(stdout)
                exit(0)
            case "remove":
                guard options.trashRoot != nil, !remover.dryRun else { exit(2) }
                @MainActor func picture() -> [String: Any] {
                    ["names": level.items.map(\.name), "total": level.folder.size, "toast": toast?.lines.first ?? "", "failures": toast?.failures ?? []]
                }
                var report: [String: Any] = ["removed": item.name, "before": picture()]
                requestRemoval(of: [item])
                confirmFirst()
                confirmSecond()
                try? await Task.sleep(for: .seconds(2))
                report["afterRemove"] = picture()
                report["inTrash"] = friendlyPath(of: item).flatMap { remover.trashTarget(for: $0) }.map { FileManager.default.fileExists(atPath: $0) } ?? false
                undo()
                try? await Task.sleep(for: .seconds(2))
                report["afterUndo"] = picture()
                let data = (try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])) ?? Data()
                print(String(decoding: data, as: UTF8.self))
                fflush(stdout)
                exit(0)
            default: break
            }
        }
    }
}

/// A closure as the target of a menu item
@MainActor
final class MenuAction: NSObject {
    private let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func fire() { run() }
}
