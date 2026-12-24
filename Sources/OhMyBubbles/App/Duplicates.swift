import AppKit
import BubbleCore
import BubbleScan

/// Duplicates: files with the same content. The search reads only, in the background at low priority, and stops
/// for a scan or a removal. Removing goes through the normal selection and its two confirmations
extension AppState {
    /// After a scan or a round of changes. Quiet rounds come every few seconds: for them at most once in ten minutes
    func findDuplicates(force: Bool = false) {
        guard looksForDuplicates, options.demo == nil || options.demo == "duplicates", !options.smoke else { return }
        guard force || Date().timeIntervalSince(lastDuplicateRun) > 600 else { return }
        // the Mac is busy, hot or short of memory: the search waits and starts by itself when that is over
        guard resourcePlan.duplicates else {
            duplicatesHeld = true
            return
        }
        guard let tree = readTree({ $0 }) else { return }
        pauseDuplicates()
        lastDuplicateRun = Date()
        let token = Locked(false)
        duplicateToken = token
        let root = rootPath
        let uuid = isBootDisk ? (volume?.uuid ?? "") : ""
        let store = ScanCache.standard()
        // a made-up folder of a check keeps no hash file in the owner's cache
        let keeps = isBootDisk
        duplicateProgress = DuplicateScanner.Progress()
        let memory = hashMemory
        let began = (usage: ProcessUsage.now(), at: Date())
        Task {
            let result = await Task.detached(priority: .background) { () -> [DuplicateGroup]? in
                let candidates = DuplicateFinder.candidates(in: tree) { token.withLock { $0 } }
                // what earlier searches of this launch read (also the stopped ones), else the file of the last launch
                var cache = memory.withLock { $0 }
                if cache.entries.isEmpty, keeps { cache = store.loadHashes(volumeUUID: uuid) }
                let found = DuplicateScanner.run(root: root, candidates: candidates, cache: cache, cancelled: token, learned: memory) { progress in
                    Task { @MainActor [weak self] in
                        guard let self, duplicateToken === token else { return }
                        duplicateProgress = progress
                    }
                }
                // stopped or done, what was read is kept: a search that is paused again and again still gets there
                if keeps { store.saveHashes(memory.withLock { $0 }, volumeUUID: uuid) }
                guard let found else { return nil }
                return found.groups
            }.value
            guard duplicateToken === token else { return }
            // one line for whoever started the app from a terminal (and for `make memcheck`): what the search cost
            let ended = ProcessUsage.now()
            FileHandle.standardError.write(Data(
                "duplicates finished: \(result?.count ?? 0) groups, \(String(format: "%.1f", Date().timeIntervalSince(began.at))) s, cpu \(String(format: "%.2f", ended.cpuSeconds - began.usage.cpuSeconds)) s, memory \(began.usage.footprint / 1_000_000) -> \(ended.footprint / 1_000_000) MB\n".utf8))
            duplicateToken = nil
            duplicateProgress = nil
            guard let result else { return }
            duplicates = result
            twinIDs = Set(result.filter { !$0.alreadyShared }.flatMap { $0.files.map(\.fileID) })
            pickedKeepers = pickedKeepers.filter { picked in result.contains { $0.id == picked.key } }
            rebuild(animated: false)
        }
    }

    /// A scan or a removal starts: the search steps aside; the next round starts it again and the cache makes that short
    func pauseDuplicates() {
        duplicateToken?.withLock { $0 = true }
        duplicateToken = nil
        duplicateProgress = nil
        lastDuplicateRun = .distantPast
    }

    var duplicateSummary: (bytes: Int64, groups: Int) { DuplicateFinder.summary(duplicates) }

    /// The chip in the toolbar is worth showing from 100 MB up
    var showsDuplicateChip: Bool { duplicateSummary.bytes >= 100_000_000 }

    func toggleDuplicates() {
        showsDuplicates.toggle()
        if showsDuplicates { showsSuggestions = false }
    }

    /// Bytes of duplicate copies inside the folder of this bubble; for a file: its own size when it has a twin
    func duplicateBytes(of item: LevelItem) -> Int64 {
        guard !duplicates.isEmpty, item.isReal, case .folder(let path, _) = history.current else { return 0 }
        if !item.isDirectory { return twinIDs.contains(item.id) ? item.logical : 0 }
        return DuplicateFinder.bytes(inside: path + [item.name], of: duplicates)
    }

    func keeper(of group: DuplicateGroup) -> DuplicateFile? {
        pickedKeepers[group.id].flatMap { path in group.files.first { $0.path == path } } ?? group.keeper(keepRule)
    }

    func keep(_ file: DuplicateFile, in group: DuplicateGroup) { pickedKeepers[group.id] = file.path }

    private func fullPath(_ file: DuplicateFile) -> String { PathDisplay.friendly(PathDisplay.join(rootPath, file.path), firmlinks: firmlinks) }

    func shownPath(_ file: DuplicateFile) -> String { shortPath(PathDisplay.join(rootPath, file.path)) }

    /// Everything but the copy that stays goes into the normal selection, the copy that stays goes out of it.
    /// Protected places are never offered
    func selectOthers(of group: DuplicateGroup) {
        guard let kept = keeper(of: group) else { return }
        func known(_ file: DuplicateFile) -> LevelItem? {
            readTree { tree -> LevelItem? in
                let found = tree.resolve(file.path)
                return found.matched == file.path.count ? tree.item(found.node) : nil
            } ?? nil
        }
        func info(_ item: LevelItem) -> SelectionRules.Info { .init(size: item.size, fileID: item.id, flags: item.flags) }
        var others: [(file: DuplicateFile, info: SelectionRules.Info)] = []
        var skipped = 0
        for file in group.others(keepRule, picked: pickedKeepers[group.id]) {
            guard let item = known(file), !remover.policy.verdict(path: fullPath(file), flags: item.flags).isBlocked else {
                skipped += 1
                continue
            }
            others.append((file, info(item)))
        }
        selection.pick(others, keeping: kept, info: known(kept).map(info) ?? .init(size: 0, fileID: kept.fileID))
        selectionChanged()
        if skipped > 0 { show(Toast(lines: [trn("%lld copies are protected or gone and were left out", skipped)])) }
    }

    func reveal(_ file: DuplicateFile) {
        jump(to: file.path)
        setFocus(level.items.first { $0.name == file.name }?.id)
    }

    /// "Merge into clones": the other copies become APFS clones of the one that stays. Nothing is removed, every
    /// name keeps its content, the space of the copies comes back. Asked once, per group
    func mergeIntoClones(_ group: DuplicateGroup) {
        guard let kept = keeper(of: group), !options.dryRun else { return }
        let others = group.files.filter { $0.path != kept.path && $0.storage != kept.storage }
        guard !others.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = tr("Turn the copies of \"%@\" into clones?", kept.name)
        alert.informativeText = tr("Every copy stays where it is and opens as before, but they will share one piece of the disk, which frees about %@. The content is compared byte by byte first. Changing one copy later does not change the others", ByteFormat.string(Int64(others.count) * group.size))
        alert.addButton(withTitle: tr("Cancel"))
        alert.addButton(withTitle: tr("Make clones"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        pauseDuplicates()
        let keeperPath = PathDisplay.join(rootPath, kept.path)
        let copies = others.map { PathDisplay.join(rootPath, $0.path) }
        let policy = remover.policy
        let friendly = others.map { fullPath($0) }
        Task {
            let failed = await Task.detached { () -> Int in
                var failed = 0
                for (copy, shown) in zip(copies, friendly) {
                    // the same places the app never removes from are never rewritten either
                    if policy.verdict(path: shown).isBlocked { failed += 1; continue }
                    do { try CloneMerger.replace(copy: copy, withCloneOf: keeperPath) } catch { failed += 1 }
                }
                return failed
            }.value
            let done = copies.count - failed
            var lines = [trn("%lld copies now share their space with the one that stays", done)]
            if failed > 0 { lines.append(trn("%lld copies were left as they are: they changed or could not be written", failed)) }
            show(Toast(lines: lines))
            // folders of the copies changed on disk: the live watcher reads them again, then the search runs again
            if !isLive { rescan() }
        }
    }
}
