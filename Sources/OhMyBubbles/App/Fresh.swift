import AppKit
import BubbleCore
import BubbleScan

/// One thing found by name
struct SearchHit: Identifiable, Equatable {
    var id: UInt32
    var name: String
    /// Below the scan root, the item itself last
    var path: [String]
    var size: Int64
    var isDirectory: Bool
}

/// Release 1.1 "Fresh": the picture follows the disk by itself, a folder can be scanned on its own, things are
/// found by name
extension AppState {
    // MARK: following the disk

    /// With a cached picture and a remembered event the launch asks the file system what changed since, and reads
    /// only those folders. false: nothing to catch up from, the caller scans everything
    func catchUp() -> Bool {
        guard keepsFresh, isBootDisk, cached != nil, options.demo == nil || options.demo == "live", !options.smoke,
            let since = ScanCache.standard().loadEvent(volumeUUID: volume?.uuid ?? ""),
            FullDiskAccess.isGranted || Preferences.onboarding == .notNow
        else { return false }
        if FullDiskAccess.isGranted { Preferences.onboarding = .granted }
        setLimited(!FullDiskAccess.isGranted)
        appliedEvent = since
        catchingUp = true
        startWatching(since: since)
        Task {
            // a history that never ends is as good as none
            try? await Task.sleep(for: .seconds(20))
            if catchingUp { finishCatchUp(fullScan: true) }
        }
        return true
    }

    func startWatching(since: UInt64?) {
        guard watcher == nil, started else { return }
        let root = rootPath
        let watcher = ChangeWatcher(root: root, since: since) { [weak self] batch in
            func followed(_ paths: [String]) -> Set<[String]> {
                Set(paths.compactMap { path in
                    guard let components = ChangePlan.components(of: path, root: root, dataVolume: PathDisplay.dataVolume),
                        !ChangePlan.isNoise(components, bundleID: AppIdentity.bundleID)
                    else { return nil }
                    return components
                })
            }
            let changes = ChangePlan.Changes(folders: followed(batch.folders), whole: followed(batch.wholeFolders))
            Task { @MainActor in self?.changesArrived(changes, batch: batch) }
        }
        guard watcher.start() else { return }
        self.watcher = watcher
        liveTimer?.invalidate()
        liveTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.applyChanges(quiet: true) }
        }
    }

    func stopWatching() {
        watcher?.stop()
        watcher = nil
        liveTimer?.invalidate()
        liveTimer = nil
        pendingChanges = ChangePlan.Changes()
        catchingUp = false
    }

    private func changesArrived(_ changes: ChangePlan.Changes, batch: ChangeWatcher.Batch) {
        guard watcher != nil else { return }
        pendingChanges.formUnion(changes)
        seenEvent = max(seenEvent, batch.lastEvent)
        if catchingUp {
            if batch.needsFullScan || pendingChanges.count > ChangePlan.fullScanAbove {
                finishCatchUp(fullScan: true)
            } else if batch.historyDone {
                finishCatchUp(fullScan: false)
            }
        } else if batch.needsFullScan, pictureAge.eventsDropped(reading: scanning || grafting) {
            scanOrKeep(why: "the file system dropped events")
        }
    }

    private func finishCatchUp(fullScan: Bool) {
        guard catchingUp else { return }
        catchingUp = false
        FileHandle.standardError.write(Data("catch up: \(pendingChanges.count) changed folders, full scan \(fullScan)\n".utf8))
        if fullScan {
            let count = pendingChanges.count
            pendingChanges = ChangePlan.Changes()
            scanOrKeep(why: "catch up after the launch: \(count) changed folders (limit \(ChangePlan.fullScanAbove)), dropped events, or no end of the history in 20 s")
        } else if pendingChanges.isEmpty {
            justFinished = true
            Task {
                try? await Task.sleep(for: .seconds(3))
                if !scanning { justFinished = false }
            }
        } else {
            // the folders that changed while the app was closed are read like any later change: no "refreshing..."
            catchUpWaits = true
            applyChanges(quiet: true)
        }
    }

    /// Reads the folders that changed again. Quiet rounds (the timer) wait until the window can be seen and the app is idle
    func applyChanges(quiet: Bool) {
        // after a stop for memory nothing starts by itself: the next scan is the user's
        guard !pendingChanges.isEmpty, !scanning, !grafting, nothingQueued, !catchingUp, cached != nil, card == .none, removal == nil, stoppedFor == nil else { return }
        // nobody looks at a hidden or covered window: the changes wait
        if quiet, !catchUpWaits, options.demo != "live", !NSApp.windows.contains(where: { $0.isVisible && $0.occlusionState.contains(.visible) }) { return }
        catchUpWaits = false
        FileHandle.standardError.write(Data("changes: \(pendingChanges.count) folders, quiet \(quiet)\n".utf8))
        applyingChanges = pendingChanges
        applyingEvent = seenEvent
        pendingChanges = ChangePlan.Changes()
        liveRun = quiet
        let steps = ChangePlan.plan(applyingChanges) { path in
            (readTree { tree -> Int? in
                let found = tree.resolve(path)
                return found.matched == path.count ? Int(tree.items[Int(found.node)]) : nil
            }) ?? nil
        }
        FileHandle.standardError.write(Data("plan: \(steps.count) folders, \(steps.filter(\.shallow).count) of them list only\n".utf8))
        if steps.count > ChangePlan.fullScanAbovePlanned {
            applyingChanges = ChangePlan.Changes()
            applyingEvent = 0
            liveRun = false
            scanOrKeep(why: "\(steps.count) folders to read again (limit \(ChangePlan.fullScanAbovePlanned))")
        } else {
            rescan(steps)
        }
    }

    /// Loud scans only: the quiet rounds that follow the disk show no spinner, no panel, no Stop
    var scanningLoud: Bool { scanning && !liveRun }
    var isLive: Bool { watcher != nil && !catchingUp }

    // MARK: another folder

    /// A folder of its own gets a window of its own: one more copy of the app, started on that folder
    func openFolder(_ path: String) {
        let bundle = Bundle.main.bundlePath
        guard bundle.hasSuffix(".app") else { return }
        let task = Process()
        task.executableURL = URL(filePath: "/usr/bin/open")
        task.arguments = ["-n", bundle, "--args", "--open=" + path]
        try? task.run()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("Scan")
        panel.message = tr("Choose a folder or a disk to see as bubbles")
        if panel.runModal() == .OK, let url = panel.url { openFolder(url.path(percentEncoded: false)) }
    }

    // MARK: search

    func toggleSearch() {
        showsSearch.toggle()
        if !showsSearch {
            searchText = ""
            searchHits = []
        }
    }

    /// Names below the folder on screen, biggest first. Runs off the main thread; a newer text wins
    func runSearch() {
        searchRun += 1
        let run = searchRun
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2, let tree = readTree({ $0 }) else {
            searchHits = []
            searching = false
            return
        }
        let base = location.path
        searching = true
        Task {
            // typing: wait for a pause
            try? await Task.sleep(for: .milliseconds(250))
            guard run == searchRun else { return }
            let hits = await Task.detached { () -> [SearchHit] in
                let found = tree.resolve(base)
                guard found.matched == base.count else { return [] }
                return tree.search(text, under: found.node, limit: 100).map {
                    SearchHit(
                        id: $0, name: tree.name(of: $0), path: tree.components(of: $0), size: tree.size[Int($0)],
                        isDirectory: tree.flags(of: $0).contains(.directory))
                }
            }.value
            guard run == searchRun else { return }
            searchHits = hits
            searching = false
        }
    }

    /// Goes to the folder of a found item and puts the keyboard ring on it
    func reveal(_ hit: SearchHit) {
        showsSearch = false
        searchText = ""
        searchHits = []
        jump(to: hit.path)
        setFocus(level.items.first { $0.name == hit.name }?.id)
    }

    /// The row of the list was picked: the ring goes to its bubble
    func focusFromList(_ id: UInt64?) {
        guard id != focus else { return }
        setFocus(id)
    }
}
