import AppKit
import BubbleCore
import BubbleScan
import Observation

/// Everything the window shows, on the main actor. The scanner threads are reached only through `ScanEngine`
@MainActor
@Observable
final class AppState {
    enum Card { case none, ask, waiting }

    struct Hover: Equatable {
        var item: LevelItem
        var point: CGPoint
        var path: String
    }

    let options: LaunchOptions
    @ObservationIgnored let canvas = BubbleCanvasView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))

    private(set) var volume: VolumeInfo?
    private(set) var history: History<Location>
    private(set) var level = Level()
    private(set) var hover: Hover?
    /// The file or package that was clicked: its card with the actions stays until the next click
    var pinned: Hover?
    /// The removal being confirmed: dialog 1, then dialog 2
    var removal: RemovalRequest?
    var permanent: Bool {
        didSet { Preferences.permanent = permanent }
    }
    var toast: Toast?
    /// What is selected for removal, across folders. Lives as long as the app is open
    var selection = SelectionRules()
    /// The bubble the keyboard is on
    var focus: UInt64?
    /// Bytes the selection really frees (clones and hard links counted honestly); nil while it is measured
    var willFree: Int64?
    /// The same for the removal in the dialogs
    var removalMeasure: FreedSpace?
    var showsReview = false
    var canUndo = false
    /// The folder being read again, as a path below the root; nil while the whole disk is scanned
    private(set) var scope: [String]?
    var sort: SortMode {
        didSet {
            Preferences.sort = sort
            rebuild(animated: true)
        }
    }
    var theme: Preferences.Theme {
        didSet {
            Preferences.theme = theme
            applyTheme()
        }
    }
    /// Every text follows at once: views read it through `tr`, the canvas is drawn again here
    var language: Strings.Language {
        didSet {
            guard language != oldValue else { return }
            Preferences.language = language
            Strings.use(language)
            rebuild(animated: false)
        }
    }
    var scheme: BubbleScheme {
        didSet {
            Preferences.scheme = scheme
            rebuild(animated: true)
        }
    }
    var opensLastFolder: Bool {
        didSet { Preferences.opensLastFolder = opensLastFolder }
    }
    /// Never ask for Full Disk Access: scan what is allowed, protected folders are locked bubbles
    var limitedMode: Bool {
        didSet { Preferences.limitedMode = limitedMode }
    }
    var bubbleLimit: Int {
        didSet {
            Preferences.bubbleLimit = bubbleLimit
            rebuild(animated: true)
        }
    }
    var card = Card.none
    /// Scanning without Full Disk Access: protected folders are shown locked
    private(set) var limited = false
    private(set) var scanning = false
    /// What the running scan has done so far, refreshed at most 10 times a second
    private(set) var progress = ScanEngine.Progress.none
    private(set) var activity = ScanEngine.Activity.none
    private(set) var scanStarted: Date?
    private(set) var scanSeconds: Double = 0
    /// The user pressed Stop: the picture on screen is partial or the old one
    private(set) var stopped = false
    /// True for 3 seconds after a scan ends ("Up to date")
    var justFinished = false
    /// The panel with one row per scanner thread, opened by a click on the status line
    var showsActivity: Bool {
        didSet { Preferences.showsActivity = showsActivity }
    }
    private(set) var scannedAt: Date?
    /// Asking the file system what changed while the app was closed, before anything is read again
    var catchingUp = false
    /// The scan that runs now only follows changes on the disk: it works quietly, no panel, no "Up to date"
    var liveRun = false
    var keepsFresh: Bool {
        didSet {
            Preferences.keepsFresh = keepsFresh
            if keepsFresh { startWatching(since: nil) } else { stopWatching() }
        }
    }
    /// A whole-disk scan may start by itself (Settings -> Scanning, off by default: owner request R27)
    var refreshesAutomatically: Bool = false {
        didSet { Preferences.refreshesAutomatically = refreshesAutomatically }
    }
    /// More changed on the disk than following could take in, and no scan was started for it: the status line says
    /// the picture is old until the user scans
    var pictureIsOld: Bool { pictureAge.isOld }
    var pictureAge = PictureAge()
    /// When the last whole-disk scan ended, finished or stopped
    @ObservationIgnored private var wholeScanEnded: Date?
    /// The first round after a launch reads what changed while the app was closed, whether the window shows or not
    @ObservationIgnored var catchUpWaits = false
    @ObservationIgnored private var scannedOnce = false
    /// The list of the folder on screen next to the bubbles
    var showsList: Bool {
        didSet { Preferences.showsList = showsList }
    }
    var showsSearch = false
    /// What the rules of BubbleCore suggest to remove in the picture on screen
    var suggestions: [SuggestionRow] = []
    var showsSuggestions = false
    /// Groups of files with the same content, biggest win first
    var duplicates: [DuplicateGroup] = []
    var duplicateProgress: DuplicateScanner.Progress?
    var showsDuplicates = false
    var keepRule = KeepRule.newest
    /// Group id -> the path of the copy the user picked to stay
    var pickedKeepers: [String: [String]] = [:]
    /// File ids of files that have a twin with its own storage: the canvas marks them
    @ObservationIgnored var twinIDs = Set<UInt64>()
    @ObservationIgnored var duplicateToken: Locked<Bool>?
    /// Hashes the searches of this launch have read, also the ones that were stopped half way
    @ObservationIgnored let hashMemory = Locked(HashCache())
    @ObservationIgnored var lastDuplicateRun = Date.distantPast
    @ObservationIgnored var lastRoundQuiet = false
    /// What the finished folders of the running round added up to, when the round began, how many are done
    @ObservationIgnored var roundBase = ScanEngine.Progress.none
    @ObservationIgnored var roundStarted: Date?
    @ObservationIgnored var roundSteps = 0
    var unreadableOwn = 0
    var looksForDuplicates: Bool {
        didSet {
            Preferences.looksForDuplicates = looksForDuplicates
            if looksForDuplicates { findDuplicates(force: true) } else {
                pauseDuplicates()
                duplicates = []
                twinIDs = []
                rebuild(animated: false)
            }
        }
    }
    @ObservationIgnored var suggestRun = 0
    /// "Safe to remove" rows are checked when the panel opens. Off unless the user turns it on
    var preselectSafe: Bool {
        didSet { Preferences.preselectSafe = preselectSafe }
    }
    var searchText = "" {
        didSet { if searchText != oldValue { runSearch() } }
    }
    var searchHits: [SearchHit] = []
    var searching = false
    private(set) var unreadable = 0
    private(set) var hasMetal = true

    // the scan: `engine` is the running or finished one, `cached` is the last picture shown until a running
    // scan finishes
    @ObservationIgnored private(set) var engine: ScanEngine?
    @ObservationIgnored var cached: FileTree?
    @ObservationIgnored private var showsEngine = false
    @ObservationIgnored private(set) var rootPath = PathDisplay.dataVolume
    @ObservationIgnored private(set) var isBootDisk = true
    /// `oh-my-bubbles <file>`: the name and the size of the one bubble
    @ObservationIgnored private(set) var rootFile: (name: String, size: Int64)?
    @ObservationIgnored private(set) var firmlinks: [String] = []
    @ObservationIgnored var remover: Remover
    /// Settings -> Removed items: the list, the size of the Trash (nil until measured) and what the last action did
    var removedItems: [RemovedItem] = []
    var trashBytes: Int64?
    var removedNote: String?
    @ObservationIgnored var removedRun = 0
    @ObservationIgnored private(set) var rescanQueue: [[String]] = []
    /// Folders whose own list changed while what lies deeper did not: only the list is read again
    @ObservationIgnored private var shallowQueue: [[String]] = []
    /// For the list-only scan that runs now: the folders it leaves out, they keep what the picture has
    @ObservationIgnored private var scopeKeeps: Set<String>?
    var nothingQueued: Bool { rescanQueue.isEmpty && shallowQueue.isEmpty }
    /// A folder read again is being put into the picture
    @ObservationIgnored private(set) var grafting = false
    /// Folders put into the picture the fast way since the tree was last compacted
    @ObservationIgnored private var grafts = 0
    /// Records in the tree when it was last tidy; what grafts add on top of that is leftovers
    @ObservationIgnored private var liveNodes = 0
    @ObservationIgnored private var working: TreeBox?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var unsaved = false
    @ObservationIgnored var watcher: ChangeWatcher?
    @ObservationIgnored var pendingChanges = ChangePlan.Changes()
    @ObservationIgnored var applyingChanges = ChangePlan.Changes()
    /// The last event the watcher delivered, the one being applied, and the one the picture is true up to
    @ObservationIgnored var seenEvent: UInt64 = 0
    @ObservationIgnored var applyingEvent: UInt64 = 0
    @ObservationIgnored var appliedEvent: UInt64 = 0
    @ObservationIgnored var liveTimer: Timer?
    @ObservationIgnored var searchRun = 0
    @ObservationIgnored var toastRun = 0
    @ObservationIgnored var measureToken: Locked<Bool>?
    @ObservationIgnored private var siblings: [VolumeInfo.Sibling] = []
    @ObservationIgnored private(set) var details: [String: [LevelItem]] = [:]
    @ObservationIgnored private var detailOrder: [String] = []
    @ObservationIgnored private var place = 0
    /// Where the keyboard ring was in a place when it was left; forward puts it back
    @ObservationIgnored private var focusLeft: [Location: UInt64] = [:]
    /// The folder that was just left by a mouse click: no ring on it, but Up and Down go on from it
    @ObservationIgnored var focusAnchor: UInt64?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var generation = 0
    /// Held while a scan runs: without it macOS naps an app whose window is covered and the scan crawls
    @ObservationIgnored private var scanActivity: NSObjectProtocol?
    @ObservationIgnored private var statusPace = RateLimiter(interval: 0.1)
    @ObservationIgnored private var picturePace = RateLimiter(interval: 0.25)
    /// When the level of a running scan was last packed from scratch (system uptime)
    @ObservationIgnored private var lastRepack: TimeInterval = 0
    @ObservationIgnored private var expectedBytes: Int64 = 0
    @ObservationIgnored let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    @ObservationIgnored private(set) var started = false

    // MARK: what the app itself uses (R24, R25; the code is in Resources.swift)

    /// Memory, processor time, threads and disk reads of this process, looked up once a second
    var usage = ProcessUsage()
    /// Processor use right now; 100 is one core kept busy
    var cpuPercent = 0.0
    /// Why the app holds back right now; nil when it runs free
    var holdReason: ResourcePolicy.Reason?
    var memoryLevel = ResourcePolicy.MemoryLevel.fine
    /// The app stopped its own work because of memory; stays until the next scan is started
    var stoppedFor: ResourcePolicy.Reason?
    var showsUsage: Bool = true {
        didSet { Preferences.showsUsage = showsUsage }
    }
    var memoryBudget: Int64 = ResourcePolicy.defaultBudget {
        didSet {
            Preferences.memoryBudget = memoryBudget
            checkResources()
        }
    }
    @ObservationIgnored var usageTimer: Timer?
    @ObservationIgnored var usageMark: (cpu: Double, at: TimeInterval)?
    @ObservationIgnored var cpuSamples: [Double] = []
    @ObservationIgnored var usageTicks = 0
    @ObservationIgnored var systemLoad = SystemLoad()
    @ObservationIgnored var pressureSource: DispatchSourceMemoryPressure?
    @ObservationIgnored var systemPressure = ResourcePolicy.Pressure.normal
    /// Seconds in a row other programs kept the Mac busy (or left it alone): the scan backs off after three
    @ObservationIgnored var busySeconds = 0
    @ObservationIgnored var othersAreBusy = false
    @ObservationIgnored var resourcePlan = ResourcePolicy.plan(ResourcePolicy.Inputs())
    /// The duplicate search was paused by the plan and starts again when the plan allows
    @ObservationIgnored var duplicatesHeld = false
    @ObservationIgnored var quitting = false
    @ObservationIgnored var onSmokeReady: (() -> Void)?

    init(options: LaunchOptions) {
        self.options = options
        Preferences.keepsNothing = options.demo != nil || options.smoke || options.benchCanvas
        // the real app, first launch under the new bundle id: its cache, removal log and settings move over
        if Bundle.main.bundleIdentifier == AppIdentity.bundleID, !Preferences.keepsNothing, options.root == nil { IdentityMigrator.run() }
        history = History(.disk)
        sort = Preferences.sort
        theme = Preferences.theme
        Localization.load()
        let chosen = Preferences.language
        Strings.use(chosen)
        language = chosen
        scheme = Preferences.scheme
        opensLastFolder = Preferences.opensLastFolder
        limitedMode = Preferences.limitedMode
        preselectSafe = Preferences.preselectSafe
        looksForDuplicates = Preferences.looksForDuplicates
        showsActivity = Preferences.showsActivity
        showsUsage = Preferences.showsUsage
        memoryBudget = options.memoryLimitMB.map { Int64(max($0, 16)) * 1_000_000 } ?? Preferences.memoryBudget
        keepsFresh = Preferences.keepsFresh
        refreshesAutomatically = Preferences.refreshesAutomatically
        showsList = Preferences.showsList
        bubbleLimit = Preferences.bubbleLimit
        permanent = Preferences.permanent
        let homePath = "/" + home
        let bundle = Bundle.main.bundlePath
        remover = Remover(
            policy: ProtectionPolicy(home: homePath, appPath: bundle.hasSuffix(".app") ? bundle : ""),
            log: options.trashRoot.map { RemovalLog(folder: $0 + "-log") } ?? RemovalLog.standard(), home: homePath)
        remover.dryRun = options.dryRun
        remover.trashRoot = options.trashRoot
        // a scan of one folder never removes anything outside it
        remover.allowedRoot = options.root
        hasMetal = canvas.hasMetal
        canvas.slow = options.slow
        canvas.freeze = options.freeze
        canvas.actions = BubbleCanvasView.Actions(
            click: { [weak self] in self?.click($0, at: $1, select: $2) },
            key: { [weak self] in self?.key($0) },
            menu: { [weak self] in self?.showMenu($0, event: $1) },
            clickOutside: { [weak self] in
                guard let self else { return }
                if pinned != nil { unpin() } else { goUp() }
            },
            hover: { [weak self] in self?.hover($0, at: $1) },
            back: { [weak self] in self?.goBack() },
            forward: { [weak self] in self?.goForward() },
            resized: { [weak self] in self?.rebuild(animated: false) })
    }

    func applyTheme() {
        switch theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: launch

    func start() {
        guard !started else { return }
        started = true
        applyTheme()
        startResourceWatch()
        if options.benchCanvas {
            runCanvasBenchmark()
            return
        }
        if options.smoke { onSmokeReady = { [weak self] in self?.finishSmoke() } }
        if options.demo != nil, options.root != nil { onSmokeReady = { [weak self] in self?.runDemo() } }
        canUndo = !options.dryRun && remover.canUndo
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopEverythingForQuit() }
        }
        volume = try? VolumeInfo.boot()
        if let file = options.rootFile {
            // one file: its bubble is the whole picture, nothing is scanned and nothing can be opened
            let url = URL(filePath: file)
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            rootFile = (url.lastPathComponent, Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0))
            rootPath = (file as NSString).deletingLastPathComponent
            isBootDisk = false
            rebuild(animated: false)
            printStart()
            return
        }
        if let bad = options.badArgument {
            show(Toast(lines: [], failures: [tr("'%@' is not a folder or a file, showing the whole disk", bad)]))
        }
        if let root = options.root {
            rootPath = root
            isBootDisk = false
        } else if !FileManager.default.fileExists(atPath: PathDisplay.dataVolume) {
            rootPath = "/"
        }
        if isBootDisk {
            firmlinks = PathDisplay.firmlinks(parsing: (try? String(contentsOfFile: "/usr/share/firmlinks", encoding: .utf8)) ?? "")
            siblings = VolumeInfo.containerVolumes()
            let last = opensLastFolder ? Preferences.lastLocation : .disk
            if last != .disk {
                history.visit(.folder(path: [], skip: 0))
                history.visit(last)
            }
            rebuild(animated: false)
            printStart()
            Task {
                // the last picture first (a fraction of a second), then the question of access and the fresh scan
                await loadCache()
                if !catchUp() { scanOrKeep(why: "no history of changes to catch up from") }
            }
            return
        }
        // a folder typed after the command starts as one bubble, like the disk; the checks start inside it
        if !options.startsAtRoot { history.visit(.folder(path: options.path, skip: 0)) }
        rebuild(animated: false)
        printStart()
        decideAccess()
    }

    /// `--report-start`: the first picture in one JSON line, then the app quits before it reads anything
    private func printStart() {
        guard options.printStart else { return }
        let report: [String: Any] = [
            "location": history.current == .disk ? "first bubble" : "inside", "name": level.items.first?.name ?? "",
            "bubbles": level.items.count, "folder": rootFile == nil, "wholeDisk": isBootDisk,
            "root": rootFile == nil ? rootPath : PathDisplay.join(rootPath, [rootFile?.name ?? ""]),
            "notice": toast?.failures.first ?? "",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]) {
            print(String(decoding: data, as: UTF8.self))
        }
        exit(0)
    }

    /// Following the disk cannot make the picture true (see `ChangePlan.overflow`): the whole disk is read again
    /// only when there is no picture or the user allowed that; else the picture stays and is marked old.
    /// One line for whoever started the app from a terminal says which it was and why
    func scanOrKeep(why: String) {
        let choice = ChangePlan.overflow(
            hasPicture: cached != nil, automatic: refreshesAutomatically,
            sinceWholeScan: wholeScanEnded.map { Date().timeIntervalSince($0) })
        FileHandle.standardError.write(Data("whole-disk refresh asked: \(why) -> \(choice == .scanAll ? "scanning" : "kept the picture, marked old")\n".utf8))
        switch choice {
        case .scanAll:
            // until that scan is done the picture misses something: a stop must not make it look true
            if cached != nil { pictureAge.markOld() }
            // the first scan of a launch goes through the question of access; a later one is a plain rescan
            if scannedOnce { rescanAll() } else { decideAccess() }
        case .keepAndTell:
            pictureAge.markOld()
            if keepsFresh, options.demo == nil || options.demo == "live", !options.smoke { startWatching(since: nil) }
        }
    }

    func decideAccess() {
        if keepsFresh, options.demo == nil || options.demo == "live", !options.smoke { startWatching(since: nil) }
        if !isBootDisk || FullDiskAccess.isGranted {
            if isBootDisk { Preferences.onboarding = .granted }
            startScan(limited: false)
        } else if Preferences.onboarding == .notNow || limitedMode {
            startScan(limited: true)
        } else {
            // the one question of the app; nothing protected is touched before the answer
            card = .ask
        }
    }

    private func loadCache() async {
        let uuid = volume?.uuid ?? ""
        let root = rootPath
        let began = Date()
        let tree = await Task.detached { ScanCache.standard().load(volumeUUID: uuid, rootPath: root) }.value
        guard let tree else { return }
        cached = tree
        liveNodes = tree.count
        scannedAt = Date(timeIntervalSince1970: TimeInterval(tree.scannedAt))
        unreadable = Int(tree.unreadableCount)
        rebuild(animated: true)
        countUnreadable()
        findSuggestions()
        FileHandle.standardError.write(Data("cache shown: \(tree.count) nodes, \(String(format: "%.2f", Date().timeIntervalSince(began))) s\n".utf8))
    }

    // MARK: access card

    func openAccessSettings() {
        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
        card = .waiting
        Task {
            // some systems apply the switch to the running app, most want a relaunch: look for a while
            while card == .waiting {
                try? await Task.sleep(for: .seconds(1.5))
                if card == .waiting, FullDiskAccess.isGranted {
                    card = .none
                    Preferences.onboarding = .granted
                    startScan(limited: false)
                }
            }
        }
    }

    func answerNotNow() {
        Preferences.onboarding = .notNow
        card = .none
        if engine == nil { startScan(limited: true) }
    }

    func askForAccessAgain() { card = .ask }

    func relaunch() {
        let bundle = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(filePath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", bundle]
        try? task.run()
        NSApp.terminate(nil)
    }

    // MARK: scan

    /// Cmd-R: reads the folder on screen again; at the top level, or with nothing scanned yet, the whole disk
    func rescan() {
        guard card == .none else { return }
        if !scanning, cached != nil, case .folder(let path, _) = history.current, !path.isEmpty {
            rescanFolders([path])
        } else {
            rescanAll()
        }
    }

    func rescanAll() {
        guard card == .none else { return }
        if showsEngine, let engine, !scanning { cached = engine.snapshot() }
        engine?.cancel()
        rescanQueue = []
        shallowQueue = []
        working = nil
        showsEngine = false
        startScan(limited: limited)
    }

    /// Reads these folders again, one after another, and puts each result into the picture. Folders inside
    /// another folder of the list are covered by it
    func rescanFolders(_ paths: [[String]]) {
        var paths = paths
        if paths.contains([]), ChangePlan.overflow(hasPicture: true, automatic: refreshesAutomatically) == .keepAndTell {
            // the top folder gets only its own list read, so it does not cover the other folders of the list
            paths.removeAll { $0.isEmpty }
            if !shallowQueue.contains([]) { shallowQueue.append([]) }
        }
        for path in paths.sorted(by: { $0.count < $1.count }) where !rescanQueue.contains(where: { path.starts(with: $0) }) {
            rescanQueue.removeAll { $0.starts(with: path) }
            rescanQueue.append(path)
        }
        if !scanning { startNextRescan() }
    }

    /// The same for changes the file system reported: a small folder is read in full, of a big one only its list
    func rescan(_ steps: [ChangePlan.Step]) {
        for step in steps where step.shallow && !shallowQueue.contains(step.path) { shallowQueue.append(step.path) }
        rescanFolders(steps.filter { !$0.shallow }.map(\.path))
        if !scanning { startNextRescan() }
    }

    private func startNextRescan() {
        guard !nothingQueued, let cached = working?.tree ?? cached else {
            rescanQueue = []
            shallowQueue = []
            return
        }
        if rescanQueue.isEmpty {
            // only the list of this folder: the folders the picture already has inside are left out and kept
            var path = shallowQueue.removeFirst()
            path = Array(path.prefix(cached.resolve(path).matched))
            while !path.isEmpty, !FileManager.default.fileExists(atPath: PathDisplay.join(rootPath, path)) { path.removeLast() }
            let node = cached.resolve(path).node
            let keeps = Set(cached.children(of: node).filter { cached.flags(of: $0).contains(.directory) }.map { cached.name(of: $0) })
            startScan(limited: limited, scope: path, keeps: keeps)
            return
        }
        // a folder that is gone is read through its nearest living parent
        var path = rescanQueue.removeFirst()
        path = Array(path.prefix(cached.resolve(path).matched))
        while !path.isEmpty, !FileManager.default.fileExists(atPath: PathDisplay.join(rootPath, path)) { path.removeLast() }
        if path.isEmpty, ChangePlan.overflow(hasPicture: true, automatic: refreshesAutomatically) == .keepAndTell {
            // the top folder itself changed: only its own list is read, never the whole disk by itself
            let keeps = Set(cached.children(of: 0).filter { cached.flags(of: $0).contains(.directory) }.map { cached.name(of: $0) })
            startScan(limited: limited, scope: [], keeps: keeps)
        } else if path.isEmpty {
            rescanQueue = []
            shallowQueue = []
            rescanAll()
        } else {
            startScan(limited: limited, scope: path)
        }
    }

    func setLimited(_ value: Bool) { limited = value }

    private func startScan(limited: Bool, scope: [String]? = nil, keeps: Set<String>? = nil) {
        pauseDuplicates()
        self.limited = limited
        self.scope = scope
        scopeKeeps = keeps
        if scope == nil {
            pictureAge.wholeScanStarted()
            // a full scan covers every change reported so far; stopped, it gives them back
            applyingEvent = ChangeWatcher.currentEvent
            applyingChanges.formUnion(pendingChanges)
            pendingChanges = ChangePlan.Changes()
            liveRun = false
        }
        generation += 1
        scannedOnce = true
        let run = generation
        var scan = ScanEngine.Options(root: rootPath, rootName: volume?.name ?? "Macintosh HD")
        if !isBootDisk { scan.rootName = URL(filePath: rootPath).lastPathComponent }
        if let scope {
            scan.root = PathDisplay.join(rootPath, scope)
            scan.rootName = scope.last ?? scan.rootName
        }
        scan.volumeUUID = isBootDisk ? (volume?.uuid ?? "") : ""
        scan.threads = Preferences.effectiveThreads
        if limited {
            scan.skip = LimitedMode.skippedFolders(home: PathDisplay.dataVolume + "/" + home)
                .union(LimitedMode.skippedFolders(home: "/" + home))
        }
        if let keeps { scan.skip.formUnion(keeps.map { PathDisplay.join(scan.root, [$0]) }) }
        let engine = ScanEngine(options: scan)
        self.engine = engine
        stoppedFor = nil
        engine.allow(threads: resourcePlan.threads)
        if scanActivity == nil {
            // a background job: macOS does not put the app to sleep in the middle of it, and does not treat it as
            // something the user waits for with a hand on the mouse either
            scanActivity = ProcessInfo.processInfo.beginActivity(options: .background, reason: "Scanning the disk")
        }
        scanning = true
        stopped = false
        justFinished = false
        // the folders of one round are one job for the user: its numbers add up, its clock runs on
        if scope == nil || roundStarted == nil {
            roundBase = ScanEngine.Progress.none
            roundStarted = Date()
            roundSteps = 0
            scanSeconds = 0
        }
        progress = roundBase
        activity = ScanEngine.Activity.none
        scanStarted = roundStarted
        // what the scan should add up to, known before it starts: the used bytes of the Data volume
        expectedBytes = isBootDisk ? (siblings.first { $0.mountPoint == PathDisplay.dataVolume }?.used ?? volume.map { $0.total - $0.freeNow } ?? 0) : 0
        // for one folder: what it held last time
        if let scope, let cached {
            let found = cached.resolve(scope)
            expectedBytes = found.matched == scope.count ? cached.size[Int(found.node)] : 0
        }
        // with nothing to show yet the bubbles grow live; with a cached picture it stays until the scan is done
        showsEngine = cached == nil
        engine.start { [weak self] complete in
            Task { @MainActor in self?.scanFinished(run: run, complete: complete) }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard scanning, let engine else { return }
        let now = Date().timeIntervalSinceReferenceDate
        if statusPace.allows(at: now) {
            progress = ScanRound.sum(roundBase, engine.progress)
            activity = engine.activity
            scanSeconds = Date().timeIntervalSince(scanStarted ?? Date())
        }
        if showsEngine, !canvas.isAnimating, picturePace.allows(at: now) { rebuild(animated: true) }
    }

    func stopScan() {
        guard scanning else { return }
        stopped = true
        engine?.cancel()
    }

    /// The words of the status line while a scan runs: "about 62% · 2.1M items · 245 GB · 14 s"
    var progressText: String {
        // the percent is the ring of the Stop control
        return [tr("%@ items", progress.entries.formatted(.number.notation(.compactName))), ByteFormat.string(progress.bytes), ScanProgress.elapsed(scanSeconds)].joined(separator: " · ")
    }

    /// How far the scan is, 0...1; nil while nobody can tell (the ring spins)
    var scanFraction: Double? {
        ScanRound.fraction(
            scanned: progress.bytes, expected: expectedBytes, scoped: scope != nil, stepsDone: roundSteps,
            stepsLeft: rescanQueue.count + shallowQueue.count)
    }

    /// The folder one of the threads is reading right now, the way the user knows it
    var currentFolder: String { activity.reading.first { !$0.isEmpty }.map(shortPath) ?? "" }

    func shortPath(_ real: String) -> String {
        PathDisplay.tilde(PathDisplay.friendly(real, firmlinks: firmlinks), home: "/" + home)
    }

    private func scanFinished(run: Int, complete: Bool) {
        guard run == generation, let engine else { return }
        timer?.invalidate()
        timer = nil
        scanning = false
        if let scanActivity { ProcessInfo.processInfo.endActivity(scanActivity) }
        scanActivity = nil
        progress = ScanRound.sum(roundBase, engine.progress)
        if scope != nil {
            roundBase = progress
            roundSteps += 1
        }
        activity = ScanEngine.Activity.none
        if scope == nil { wholeScanEnded = Date() }
        justFinished = !liveRun
        Task {
            try? await Task.sleep(for: .seconds(3))
            if run == generation { justFinished = false }
        }
        // one line for whoever started the app from a terminal with its output kept; counts only, no names
        FileHandle.standardError.write(Data(
            "scan \(complete ? "finished" : "stopped"): \(progress.entries) entries, \(progress.directories) folders, \(progress.bytes) bytes, \(progress.unreadable) unreadable, \(String(format: "%.1f", Date().timeIntervalSince(scanStarted ?? Date()))) s, \(Preferences.effectiveThreads) threads\n".utf8))
        guard complete else {
            // stopped: what was read stays on screen without the pulse, nothing is cached
            pictureAge.scanStopped(wholeDisk: scope == nil)
            if scope != nil { self.engine = nil }
            roundStarted = nil
            scope = nil
            rescanQueue = []
            shallowQueue = []
            // what was being followed is not in the picture yet: it waits for the next round
            pendingChanges.formUnion(applyingChanges)
            applyingChanges = ChangePlan.Changes()
            applyingEvent = 0
            liveRun = false
            if let box = working {
                // what the round got done before it was stopped
                working = nil
                show(box.tree)
                return
            }
            rebuild(animated: true)
            return
        }
        let tree = engine.snapshot()
        self.engine = nil
        showsEngine = false
        if let scope, let base = cached {
            // one folder was read again: it replaces its old subtree, every ancestor total follows
            let real = PathDisplay.join(rootPath, scope)
            let keeps = scopeKeeps
            // a round of rescans works on a tree of its own and shows it when the round is over: the picture on
            // screen is not copied for every folder
            let box = working ?? TreeBox(base)
            working = box
            grafting = true
            Task {
                let stale = await Task.detached { () -> [String] in
                    let found = box.tree.resolve(scope)
                    guard found.matched == scope.count else { return [] }
                    var status = stat()
                    guard lstat(real, &status) == 0 else {
                        box.tree = box.tree.replacing(found.node, with: nil)
                        return []
                    }
                    // the fast way: the new content goes to the end of the tree, compacted when the round is over
                    return box.tree.graft(found.node, with: tree, keeping: keeps ?? [])
                }.value
                guard run == generation, !quitting else {
                    grafting = false
                    return
                }
                grafts += 1
                self.scope = nil
                scopeKeeps = nil
                // another folder under an old name: that one is read in full
                if !stale.isEmpty { rescanFolders(stale.map { scope + [$0] }) }
                if nothingQueued {
                    working = nil
                    var result = box.tree
                    if ResourcePolicy.compactionDue(nodes: result.count, live: liveNodes) {
                        // too many leftovers of earlier rounds: tidied now, before the picture is shown, so the tree
                        // never grows past a quarter above what the disk holds
                        let crowded = result
                        result = await Task.detached(priority: .utility) { crowded.compacted() }.value
                        guard run == generation, !quitting else {
                            grafting = false
                            return
                        }
                        grafts = 0
                    }
                    grafting = false
                    show(result)
                    onSmokeReady?()
                } else {
                    grafting = false
                    startNextRescan()
                }
            }
            return
        }
        scannedAt = Date(timeIntervalSince1970: TimeInterval(tree.scannedAt))
        show(tree)
        if nothingQueued { onSmokeReady?() } else { startNextRescan() }
    }

    /// Makes `tree` the picture: on screen, in the cache file, with fresh free space numbers
    func show(_ tree: FileTree) {
        cached = tree
        if grafts == 0 { liveNodes = tree.count }
        unreadable = Int(tree.unreadableCount)
        volume = (try? VolumeInfo.boot()) ?? volume
        if nothingQueued {
            // the round is over: the picture is true up to the event it started from
            // an old picture missed changes: its event stays where it is, so the next launch still knows
            if applyingEvent > 0, !pictureIsOld { appliedEvent = applyingEvent }
            applyingEvent = 0
            applyingChanges = ChangePlan.Changes()
            let quiet = liveRun
            roundStarted = nil
            lastRoundQuiet = quiet
            liveRun = false
            if isBootDisk { siblings = VolumeInfo.containerVolumes() }
            unsaved = true
            // quiet rounds come every few seconds on a busy disk: the cache is written once a minute, not after
            // each of them, and never on quit
            if !quiet || Date().timeIntervalSince(lastSave) > 60 { saveCache(tree) }
        }
        refreshSelection(with: tree)
        if nothingQueued {
            countUnreadable()
            findSuggestions()
            // a loud scan always looks again; quiet rounds at most once in ten minutes
            findDuplicates(force: !lastRoundQuiet)
        }
        // the lists of small files may be stale now
        details = [:]
        detailOrder = []
        rebuild(animated: true)
        if case .folder(let path, _) = history.current { loadDetail(path) }
        // last: the answer may start the next scan. The picture is true up to the event its round started from,
        // what was dropped came later
        if nothingQueued, !scanning, !grafting, pictureAge.roundFinished() {
            justFinished = false
            scanOrKeep(why: "the file system dropped events during a scan")
        }
    }

    private func saveCache(_ tree: FileTree) {
        do {
            lastSave = Date()
            unsaved = false
            let event = appliedEvent
            let boot = isBootDisk
            let compact = grafts > 0
            let seen = grafts
            Task {
                // off the main thread: drop what the fast grafts left behind, then write the cache
                let tidy = await Task.detached(priority: .utility) { () -> FileTree? in
                    let result = compact ? tree.compacted() : tree
                    if boot, (try? ScanCache.standard().save(result)) != nil, event > 0 {
                        ScanCache.standard().saveEvent(event, volumeUUID: result.volumeUUID)
                    }
                    return compact ? result : nil
                }.value
                // nothing was read since: the compact tree takes over (node numbers changed, the picture is redrawn)
                if let tidy, grafts == seen, !scanning, !grafting, working == nil {
                    grafts = 0
                    liveNodes = tidy.count
                    cached = tidy
                    unreadable = Int(tidy.unreadableCount)
                    rebuild(animated: false)
                }
            }
        }
    }

    /// Cmd-Q, the last window closed: every job is told to stop and nothing is waited for. No cache is written
    /// here: the file on disk is the last finished picture with the event it is true up to, and the next launch
    /// reads what changed since. (Before 1.3.2 the tree of the whole disk was tidied and written right here, on the
    /// main thread: the quit hung for seconds)
    func stopEverythingForQuit() {
        quitting = true
        timer?.invalidate()
        usageTimer?.invalidate()
        engine?.cancel()
        pauseDuplicates()
        stopWatching()
    }

    /// Lists that can be made again in a moment go: the small files of visited folders, search hits
    func shedCaches() {
        details = [:]
        detailOrder = []
        searchHits = []
    }

    /// The work the app stops by itself when memory runs out: the scan, the round of rescans, the search
    func stopWork(for reason: ResourcePolicy.Reason) {
        let wasWorking = scanning || duplicateToken != nil
        pauseDuplicates()
        if scanning { stopScan() }
        if wasWorking { stoppedFor = reason }
    }

    func readTree<Result>(_ body: (FileTree) -> Result) -> Result? {
        if !showsEngine, let cached { return body(cached) }
        if showsEngine, let engine { return engine.read(body) }
        return nil
    }

    private var pictureIsComplete: Bool { !showsEngine || !scanning }

    // MARK: navigation

    var location: Location { history.current }
    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }

    func go(to location: Location) {
        guard location != history.current else { return }
        focusLeft[history.current] = focus
        history.visit(location)
        arrived()
    }

    func goBack(byKeyboard: Bool = false) {
        let from = history.current
        if history.back() {
            focusLeft[from] = focus
            arrived()
            landOn(from, ring: byKeyboard)
        }
    }

    /// Into the place that was left by going back or up, with the keyboard ring where it was there
    func goForward() {
        let from = history.current
        guard history.forward() else { return }
        focusLeft[from] = focus
        arrived()
        if let ring = focusLeft[history.current], level.items.contains(where: { $0.id == ring }) { setFocus(ring) }
    }

    /// A click on the empty space, Cmd-Up: one level up. A step back in the history, so forward (the Right arrow)
    /// returns into the folder that was left (owner request R30)
    func goUp() {
        let parent: Location
        switch history.current {
        case .disk: return
        case .folder(let path, let skip):
            parent = skip > 0 ? .folder(path: path, skip: 0) : path.isEmpty ? .disk : .folder(path: Array(path.dropLast()), skip: 0)
        }
        let from = history.current
        focusLeft[from] = focus
        history.up(to: parent)
        arrived()
        landOn(from, ring: false)
    }

    /// Back in a level: the folder that was just left is where Up and Down go on from (R33). With the keyboard
    /// the ring is put on it; after a mouse click no ring is left behind, the place is only remembered
    private func landOn(_ left: Location, ring: Bool) {
        guard case .folder(let here, 0) = history.current, case .folder(let from, _) = left,
            let index = FocusMove.returning(from: from, to: here, names: level.items.map(\.name))
        else { return }
        if ring { setFocus(level.items[index].id) } else { focusAnchor = level.items[index].id }
    }

    private func arrived() {
        place += 1
        hover = nil
        pinned = nil
        canvas.marked = nil
        setFocus(nil)
        focusAnchor = nil
        if isBootDisk { Preferences.lastLocation = history.current }
        rebuild(animated: true)
        if case .folder(let path, _) = history.current { loadDetail(path) }
    }

    private func click(_ index: Int?, at point: CGPoint, select: Bool) {
        // the focus ring is for the keyboard only: a mouse click never leaves one behind
        setFocus(nil)
        if select, let index, index < level.items.count {
            toggleSelection(level.items[index])
            return
        }
        activate(index, at: point)
    }

    /// What a plain click does: open a folder, or show the card of a file or a package
    func activate(_ index: Int?, at point: CGPoint) {
        let wasPinned = pinned?.item.id
        pinned = nil
        canvas.marked = nil
        guard let index, index < level.items.count else { return }
        let item = level.items[index]
        switch history.current {
        case .disk:
            if rootFile == nil { go(to: .folder(path: [], skip: 0)) }
        case .folder(let path, let skip):
            if item.flags.contains(.aggregate) {
                if level.foldedCount > 0 { go(to: .folder(path: path, skip: skip + level.shown)) } else { loadDetail(path) }
            } else if item.canOpen, !item.isPackage {
                go(to: .folder(path: path + [item.name], skip: 0))
            } else if item.id != wasPinned {
                // a file, a package or a folder that cannot be opened: its card with the actions stays
                pin(item, at: point)
            }
        }
    }

    func pin(_ item: LevelItem, at point: CGPoint) {
        hover = nil
        pinned = Hover(item: item, point: point, path: friendlyPath(of: item) ?? "")
        canvas.marked = item.id
    }

    func unpin() {
        pinned = nil
        canvas.marked = nil
    }

    private func hover(_ index: Int?, at point: CGPoint) {
        guard pinned == nil, let index, index < level.items.count else {
            if hover != nil { hover = nil }
            return
        }
        let item = level.items[index]
        hover = Hover(item: item, point: point, path: friendlyPath(of: item) ?? "")
    }

    /// The path of a bubble of the level on screen the way the user knows it; nil for made-up bubbles
    func friendlyPath(of item: LevelItem) -> String? {
        guard item.isReal, case .folder(let path, _) = history.current else { return nil }
        return PathDisplay.friendly(PathDisplay.join(rootPath, path + [item.name]), firmlinks: firmlinks)
    }

    /// The other way round: where a path the user knows sits below the scan root
    func treePath(of friendly: String) -> [String]? {
        if ProtectionPolicy.isAt(friendly, rootPath) {
            return friendly.dropFirst(rootPath.count).split(separator: "/").map(String.init)
        }
        return isBootDisk ? friendly.split(separator: "/").map(String.init) : nil
    }

    func open(_ item: LevelItem) {
        guard item.canOpen, case .folder(let path, _) = history.current else { return }
        go(to: .folder(path: path + [item.name], skip: 0))
    }

    /// Names for the breadcrumb: the disk, then every folder down to the one on screen
    var crumbs: [(title: String, location: Location)] {
        var result: [(String, Location)] = [(rootName, .folder(path: [], skip: 0))]
        guard case .folder(let path, let skip) = history.current else { return [] }
        for index in path.indices { result.append((path[index], .folder(path: Array(path[...index]), skip: 0))) }
        if skip > 0 { result.append((tr("smaller items"), history.current)) }
        return result
    }

    var rootName: String { isBootDisk ? (volume?.name ?? "Macintosh HD") : URL(filePath: rootPath).lastPathComponent }

    // MARK: small files on demand

    /// The tree keeps files under 1 MiB as one total per folder. When a folder is opened they are listed again
    /// (one system call) so every file gets its bubble
    private func loadDetail(_ path: [String]) {
        let key = path.joined(separator: "/")
        guard details[key] == nil else { return }
        let real = PathDisplay.join(rootPath, path)
        let threshold: Int64 = 1 << 20
        Task {
            let listed = await Task.detached { () -> [LevelItem] in
                var batch = DirectoryBatch()
                _ = BulkDirectoryReader().read(path: real, into: &batch)
                return batch.entries.compactMap { entry in
                    guard entry.kind != .directory, entry.allocated < threshold else { return nil }
                    var flags = entry.stateFlags
                    if entry.linkCount > 1, entry.kind == .file { flags.insert(.hardLink) }
                    if entry.cloneRefCount > 1 { flags.insert(.clone) }
                    return LevelItem(
                        id: entry.fileID, name: batch.name(of: entry), size: entry.allocated, logical: entry.logical,
                        mtime: entry.mtime, flags: flags)
                }
            }.value
            details[key] = listed
            detailOrder.append(key)
            // only the last few folders keep their file lists
            while detailOrder.count > 6 { details[detailOrder.removeFirst()] = nil }
            if history.current.path == path, history.current != .disk { rebuild(animated: true) }
        }
    }

    // MARK: picture

    /// Made-up top-level bubbles, so the picture adds up to what the disk reports as used
    private func extras(scanned: Int64) -> [LevelItem] {
        guard isBootDisk, pictureIsComplete, let volume else { return [] }
        var result: [LevelItem] = []
        let system = siblings.first { $0.mountPoint == "/" }?.used ?? 0
        let others = siblings.filter { $0.mountPoint != "/" && $0.mountPoint != PathDisplay.dataVolume }.reduce(0) { $0 + $1.used }
        let flags: NodeFlags = [.synthetic]
        if system > 0 { result.append(LevelItem(id: LevelItem.syntheticBase + 1, name: "macOS", size: system, items: 0, flags: flags.union(.restricted))) }
        if others > 0 { result.append(LevelItem(id: LevelItem.syntheticBase + 2, name: tr("Other system volumes"), size: others, items: 0, flags: flags)) }
        let hidden = (volume.total - volume.freeNow) - scanned - system - others
        if hidden > 0 { result.append(LevelItem(id: LevelItem.syntheticBase + 3, name: tr("Hidden space"), size: hidden, items: 0, flags: flags)) }
        return result
    }

    func rebuild(animated: Bool) {
        let palette = Palette(dark: canvas.isDark, scheme: scheme)
        canvas.accent = palette.accent
        canvas.focusColor = canvas.isDark ? SIMD4(1, 1, 1, 1) : SIMD4(0.1, 0.1, 0.12, 1)
        var scene = Picture(place: place)
        switch history.current {
        case .disk:
            level = Level()
            if !isBootDisk {
                // a folder or a file given on the command line: one bubble, the ring is its share of the disk
                let size = rootFile?.size ?? readTree { $0.size.first ?? 0 } ?? 0
                let name = rootFile?.name ?? rootName
                let item = LevelItem(id: LevelItem.rootID, name: name, size: size, flags: rootFile == nil ? .directory : [])
                level.items = [item]
                level.folder = item
                let radius = LevelLayout.rootRadius(aspect: Double(canvas.levelAspect))
                let whole = volume?.total ?? 0
                let share = ByteFormat.fraction(size, of: whole)
                let sizeLine = size == 0 && scanning ? tr("Scanning...")
                    : whole > 0 ? tr("%@ · %@ of the disk", ByteFormat.string(size), ByteFormat.percent(share)) : ByteFormat.string(size)
                scene.sprites = [Sprite(
                    id: LevelItem.rootID, layer: .bubble, x: 0, y: 0, r: Float(radius), fill: palette.containerFill, ring: palette.accent,
                    style: .gauge, gauge: Float(share), ringWidth: Float(max(radius * Double(canvas.levelRadius) * 0.034, 10)),
                    label: Sprite.Label(lines: [
                        name, sizeLine, PathDisplay.friendly(rootFile == nil ? rootPath : PathDisplay.join(rootPath, [name]), firmlinks: firmlinks),
                    ], dark: !canvas.isDark), item: 0)]
                break
            }
            guard let volume else { break }
            let item = LevelItem(id: LevelItem.rootID, name: volume.name, size: volume.used, flags: .directory)
            level.items = [item]
            level.folder = item
            // the same space and margin as a level below: the disk comes as close to the edges as its folders do
            let root = LevelLayout.rootRadius(aspect: Double(canvas.levelAspect))
            scene.sprites = [Sprite(
                id: LevelItem.rootID, layer: .bubble, x: 0, y: 0, r: Float(root), fill: palette.containerFill, ring: palette.accent,
                style: .gauge, gauge: Float(ByteFormat.fraction(volume.used, of: volume.total)),
                // the ring grows with the bubble: 13 points in a bubble of 380, never thinner than 10
                ringWidth: Float(max(root * Double(canvas.levelRadius) * 0.034, 10)),
                label: Sprite.Label(lines: [
                    volume.name, tr("%@ used of %@", ByteFormat.string(volume.used), ByteFormat.string(volume.total)),
                    tr("%@ available", ByteFormat.string(volume.available)),
                ], dark: !canvas.isDark), item: 0)]
        case .folder(let path, let skip):
            let radius = Double(canvas.levelRadius)
            let key = path.joined(separator: "/")
            // while a scan fills this level in, its bubbles keep their places: only sizes change, nothing jumps
            var anchors: [UInt64: Circle] = [:]
            var aggregateAnchor: Circle?
            if scanning, showsEngine, animated, level.circles.count == level.items.count {
                for (item, circle) in zip(level.items, level.circles) {
                    if item.flags.contains(.aggregate) { aggregateAnchor = circle } else { anchors[item.id] = circle }
                }
            }
            let built = readTree { tree in
                LevelBuilder.build(
                    tree: tree, path: path, skip: skip, sort: sort, limit: bubbleLimit, radius: radius,
                    aspect: Double(canvas.levelAspect),
                    detail: details[key], extra: path.isEmpty ? extras(scanned: tree.size[0]) : [],
                    anchors: anchors, aggregateAnchor: aggregateAnchor)
            }
            guard let built else {
                level = Level()
                scene.sprites = [anchor(LevelItem.rootID)]
                break
            }
            if built.matched < path.count, !pictureIsComplete {
                // the scan has not reached this folder yet: an empty circle until it does
                level = Level()
                scene.sprites = [anchor(LevelItem.rootID)]
                break
            }
            if built.matched < path.count {
                // the folder is gone (after a rescan): its nearest living parent takes over
                history.replaceCurrent(.folder(path: Array(path.prefix(built.matched)), skip: 0))
                rebuild(animated: animated)
                return
            }
            if !anchors.isEmpty, !built.keptPlaces {
                // the places could not be kept (too much is new): a packing from scratch, at most once a second
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastRepack < 1 { return }
                lastRepack = now
            }
            level = built
            scene.sprites = sprites(for: built, palette: palette, radius: radius)
        }
        canvas.show(scene, animated: animated)
    }

    /// The folder on screen as an unseen circle that covers the canvas. Nothing is drawn for it (the breadcrumb
    /// tells where you are); it is what the zoom holds on to: the clicked bubble grows into it, and shrinks back
    private func anchor(_ id: UInt64) -> Sprite {
        Sprite(
            id: id, layer: .container, x: 0, y: 0, r: Float(max(canvas.levelAspect, 1)), fill: SIMD4(0, 0, 0, 0),
            ring: SIMD4(0, 0, 0, 0), style: .container)
    }

    private func sprites(for level: Level, palette: Palette, radius: Double) -> [Sprite] {
        var result = [anchor(level.containerID)]
        var previews: [Sprite] = []
        for (index, item) in level.items.enumerated() {
            let circle = level.circles[index]
            let fill = palette.fill(for: item, depth: 0)
            var sprite = Sprite(
                id: item.id, layer: .bubble, x: Float(circle.x), y: Float(circle.y), r: Float(circle.r), fill: fill,
                ring: palette.ring(for: fill), item: index)
            // an item that owns no bytes (a clone counted elsewhere) is better told by its name than by "0 bytes"
            sprite.pulse = scanning && item.flags.contains(.scanning)
            sprite.twin = !item.isDirectory && twinIDs.contains(item.id)
            var lines = item.size > 0 ? [item.name, ByteFormat.string(item.size)] : [item.name]
            switch selectionState(of: item) {
            case .selected:
                sprite.mark = 4
                lines[0] = "✓ " + lines[0]
            case .partial:
                sprite.mark = 8
                lines[0] = "◐ " + lines[0]
            case .none: break
            }
            if item.flags.contains(.aggregate) {
                sprite.style = .merged
                sprite.ring = palette.containerRing
                sprite.ring.w = 0.7
                sprite.ringWidth = 1.5
                lines[0] = trn("%@ smaller items", Int(item.items), shown: Int(item.items).formatted())
            } else if !item.flags.isDisjoint(with: [.unreadable, .locked]) {
                sprite.style = .hatched
            }
            if LabelFit.fit(radius: circle.r * radius) != nil {
                sprite.label = Sprite.Label(lines: lines, dark: palette.wantsDarkText(on: fill))
            }
            // a folder with a preview shows its text above the children: keep only big ones readable
            if !level.previews[index].isEmpty { sprite.fill.w = 0.55 }
            result.append(sprite)
            for child in level.previews[index] {
                let childFill = palette.fill(for: child.item, depth: 1)
                previews.append(Sprite(
                    id: child.item.id, layer: .preview,
                    x: Float(circle.x + child.circle.x * circle.r * 0.94), y: Float(circle.y + child.circle.y * circle.r * 0.94),
                    r: Float(child.circle.r * circle.r * 0.94),
                    fill: SIMD4(childFill.x, childFill.y, childFill.z, 0.6), ring: palette.ring(for: childFill), ringWidth: 0.75))
            }
        }
        return result + previews
    }

    /// Unreadable folders of the picture on screen, or of the running scan when that is what is shown
    /// Folders of the user's own that could not be read: the problem the status line names. Folders only macOS
    /// may read are normal and are not counted here; known when a picture is complete
    var unreadableNow: Int { scanning && showsEngine ? 0 : unreadableOwn }
    /// Folders only macOS can read, in the picture on screen
    var unreadableSystem: Int { scanning && showsEngine ? 0 : max(unreadable - unreadableOwn, 0) }

    /// Every folder the picture marks as unreadable, with whose it is. Asks the file system for the owner of each
    /// (a few hundred `lstat` calls): call it off the main thread
    nonisolated static func unreadableEntries(in tree: FileTree, firmlinks: [String], home: String) -> [UnreadableFolders.Entry] {
        let me = getuid()
        var result: [UnreadableFolders.Entry] = []
        for node in 0..<UInt32(tree.count) where tree.flags(of: node).contains(.unreadable) {
            let real = PathDisplay.join(tree.rootPath, tree.components(of: node))
            let path = PathDisplay.friendly(real, firmlinks: firmlinks)
            var status = stat()
            let owner: UInt32? = lstat(real, &status) == 0 ? status.st_uid : nil
            result.append(UnreadableFolders.Entry(path: path, kind: UnreadableFolders.kind(of: path, owner: owner, me: me, home: home)))
        }
        return result
    }

    func unreadableFolders() async -> [UnreadableFolders.Entry] {
        guard let tree = readTree({ $0 }) else { return [] }
        let firmlinks = self.firmlinks
        let homePath = "/" + home
        return await Task.detached { AppState.unreadableEntries(in: tree, firmlinks: firmlinks, home: homePath) }.value
    }

    /// Counts the user's own unreadable folders of the picture, off the main thread
    func countUnreadable() {
        guard let tree = readTree({ $0 }), tree.unreadableCount > 0 else {
            unreadableOwn = 0
            return
        }
        let firmlinks = self.firmlinks
        let homePath = "/" + home
        Task {
            unreadableOwn = await Task.detached {
                AppState.unreadableEntries(in: tree, firmlinks: firmlinks, home: homePath).filter { $0.kind == .yours }.count
            }.value
        }
    }

    func clearCache() {
        ScanCache.standard().clear()
    }

    /// Where the app writes down every removal; nil until the first one
    var removalLogFolder: String? {
        let folder = RemovalLog.standard().folder
        return FileManager.default.fileExists(atPath: folder) ? folder : nil
    }

    func showRemovalLog() {
        guard let folder = removalLogFolder else { return }
        NSWorkspace.shared.open(URL(filePath: folder))
    }
}

/// The tree a round of rescans works on, handed between the main actor and the one task that changes it
final class TreeBox: @unchecked Sendable {
    var tree: FileTree
    init(_ tree: FileTree) { self.tree = tree }
}
