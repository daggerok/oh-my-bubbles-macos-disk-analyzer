import AppKit
import BubbleCore
import BubbleScan

/// Selection across folders, the keyboard focus, and what the selection will free
extension AppState {
    private typealias Info = SelectionRules.Info

    func selectionPath(of item: LevelItem) -> [String]? {
        guard item.isReal, item.id != LevelItem.rootID, case .folder(let path, _) = history.current else { return nil }
        return path + [item.name]
    }

    func selectionState(of item: LevelItem) -> SelectionRules.State {
        selectionPath(of: item).map { selection.state(of: $0) } ?? .none
    }

    /// Cmd-click, X, the Select button and menu item: in, or out again
    func toggleSelection(_ item: LevelItem) {
        guard let path = selectionPath(of: item) else { return }
        if selection.state(of: path) != .selected, case .blocked(let kind) = protection(of: item) {
            show(Toast(lines: [tr("\"%@\" cannot be selected for removal: %@", item.name, kind.plain)]))
            return
        }
        selection.toggle(path, info: Info(size: item.size, fileID: item.id, flags: item.flags))
        selectionChanged()
    }

    /// Cmd-A: everything on screen that may be removed
    func selectAll() {
        guard case .folder = history.current else { return }
        for item in level.items {
            guard let path = selectionPath(of: item), !protection(of: item).isBlocked else { continue }
            selection.set(path, included: true, info: Info(size: item.size, fileID: item.id, flags: item.flags))
        }
        selectionChanged()
    }

    func clearSelection() {
        selection.clear()
        showsReview = false
        selectionChanged()
    }

    /// The Review list: drop one pick
    func deselect(_ path: [String]) {
        guard let info = selection.rules[path]?.info else { return }
        selection.set(path, included: false, info: info)
        selectionChanged()
    }

    func selectionChanged() {
        var rules = selection
        let listed = details
        _ = readTree { tree in
            rules.tidy(
                childCount: { parent in
                    let found = tree.resolve(parent)
                    guard found.matched == parent.count else { return nil }
                    let children = tree.children(of: found.node)
                    guard children.contains(where: { tree.flags(of: $0).contains(.aggregate) }) else { return children.count }
                    // small files have no node: countable only while their folder is listed
                    return listed[parent.joined(separator: "/")].map { children.count - 1 + $0.count }
                },
                info: { parent in
                    let found = tree.resolve(parent)
                    guard found.matched == parent.count else { return nil }
                    let item = tree.item(found.node)
                    return Info(size: item.size, fileID: item.id, flags: item.flags)
                })
        }
        selection = rules
        if selection.isEmpty { showsReview = false }
        rebuild(animated: false)
        measureSelection()
    }

    /// After a rescan: sizes of the picks follow the new picture, picks that are gone are dropped
    func refreshSelection(with tree: FileTree) {
        guard !selection.isEmpty else { return }
        let old = selection.rules
        selection.refresh { path in
            let found = tree.resolve(path)
            if found.matched == path.count {
                let item = tree.item(found.node)
                return Info(size: item.size, fileID: item.id, flags: item.flags)
            }
            // a small file lives in the folded total of its folder: as far as the tree knows it is still there
            if found.matched == path.count - 1,
                tree.children(of: found.node).contains(where: { tree.flags(of: $0).contains(.aggregate) })
            {
                return old[path]?.info
            }
            return nil
        }
        measureSelection()
    }

    /// The exact paths the selection stands for right now (a partly selected folder gives its selected children)
    private nonisolated static func plan(_ rules: SelectionRules, root: String) -> [[String]] {
        rules.plan { (try? FileManager.default.contentsOfDirectory(atPath: PathDisplay.join(root, $0))) ?? [] }
    }

    /// "will free about": the selected files are walked on disk in the background, clones and hard links free
    /// their bytes only when every copy is selected
    func measureSelection() {
        measureToken?.withLock { $0 = true }
        willFree = nil
        guard !selection.isEmpty else { return }
        let token = Locked(false)
        measureToken = token
        let rules = selection
        let root = rootPath
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !token.withLock({ $0 }) else { return }
            let measured = await Task.detached {
                FreedSpaceMeter.measure(
                    Self.plan(rules, root: root).map { PathDisplay.join(root, $0) }, cancelled: { token.withLock { $0 } })
            }.value
            if let measured, !token.withLock({ $0 }) { willFree = measured.freed }
        }
    }

    /// The tray's Remove and Cmd-Delete with a selection: the same two dialogs for all of it
    func removeSelection() {
        guard !selection.isEmpty else { return }
        let rules = selection
        let items = Self.plan(rules, root: rootPath).map { path -> RemovalItem in
            let friendly = PathDisplay.friendly(PathDisplay.join(rootPath, path), firmlinks: firmlinks)
            var info = rules.rules[path]?.info
            if info == nil {
                info = readTree { tree -> Info? in
                    let found = tree.resolve(path)
                    guard found.matched == path.count else { return nil }
                    let item = tree.item(found.node)
                    return Info(size: item.size, fileID: item.id, flags: item.flags)
                } ?? nil
            }
            let unchanged = rules.mustBeUnchanged(toRemove: path).map { file in
                FileStamp(
                    path: PathDisplay.friendly(PathDisplay.join(rootPath, file.path), firmlinks: firmlinks), size: file.logical, mtime: file.mtime)
            }
            return RemovalItem(
                path: friendly, fileID: info?.fileID ?? 0, size: info?.size ?? 0, flags: info?.flags.subtracting(.package) ?? [],
                unchanged: unchanged)
        }
        showsReview = false
        requestRemoval(items, fromSelection: true)
    }

    /// Review -> click a row: the folder that holds the pick comes on screen
    func jump(to path: [String]) {
        showsReview = false
        go(to: .folder(path: Array(path.dropLast()), skip: 0))
    }

    // MARK: keyboard

    func setFocus(_ id: UInt64?) {
        let changed = id != focus
        focus = id
        canvas.focused = id
        if id != nil { focusAnchor = nil }
        // the canvas is one picture for VoiceOver: the name of the bubble under the keyboard is said aloud
        if changed, let item = focusedItem, let window = NSApp.mainWindow {
            let said = item.isReal ? "\(item.name), \(ByteFormat.string(item.size))" : item.name
            NSAccessibility.post(
                element: window, notification: .announcementRequested,
                userInfo: [.announcement: said, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    var focusedItem: LevelItem? { focus.flatMap { id in level.items.first { $0.id == id } } }

    /// What Cmd-Delete, Cmd-C and X act on: the keyboard focus, else the open card, else the pointer
    var currentItem: LevelItem? { focusedItem ?? pinned?.item ?? hover?.item }

    /// The keys of the canvas (owner requests R30 and R33): Up and Down walk the items of the level in the order
    /// of its sort and stop at the ends, Tab walks the same order and goes around, Return opens, Left and Delete
    /// go back, Right goes forward, X selects, Esc drops the ring
    func key(_ key: BubbleCanvasView.Key) {
        func step(_ by: Int, wraps: Bool) {
            guard history.current != .disk else { return }
            // from the ring; without one from the folder that was just left; else from the start
            let from = (focus ?? focusAnchor).flatMap { id in level.items.firstIndex { $0.id == id } }
            if let next = FocusMove.step(from: from, count: level.items.count, by: by, wraps: wraps) { setFocus(level.items[next].id) }
        }
        switch key {
        case .left, .back: goBack(byKeyboard: true)
        case .right: goForward()
        case .up: step(-1, wraps: false)
        case .down: step(1, wraps: false)
        case .next: step(1, wraps: true)
        case .previous: step(-1, wraps: true)
        case .open: openFocused()
        case .toggle: if let item = currentItem { toggleSelection(item) }
        case .escape:
            if showsReview { showsReview = false } else if pinned != nil { unpin() } else if focus != nil { setFocus(nil) } else if scanningLoud { stopScan() }
        }
    }

    /// Return and Cmd-Down: what a click on the focused bubble does
    func openFocused() {
        if history.current == .disk {
            if rootFile == nil { go(to: .folder(path: [], skip: 0)) }
        } else if let focus, let index = level.items.firstIndex(where: { $0.id == focus }) {
            activate(index, at: canvas.center(of: focus) ?? CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY))
        }
    }

    func copyCurrentPath() {
        if let item = currentItem { copyPath(item) }
    }
}
