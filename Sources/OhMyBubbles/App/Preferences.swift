import BubbleCore
import Foundation

/// Where the app is: the disk screen, or a folder (path below the scan root) after skipping its `skip` biggest
/// items ("smaller items" opened)
enum Location: Hashable, Sendable, Codable {
    case disk
    case folder(path: [String], skip: Int)

    var path: [String] {
        if case .folder(let path, _) = self { return path }
        return []
    }
}

/// Everything the app remembers between launches. One place, plain user defaults of the app's own domain
@MainActor
enum Preferences {
    enum Theme: String, CaseIterable { case system, light, dark }
    enum Onboarding: String { case unanswered, notNow, granted }

    private static let store = UserDefaults.standard
    /// A check of the app (`--demo`, `--smoke`) changes choices to show them: none of that is kept
    static var keepsNothing = false

    private static func write(_ value: Any?, forKey key: String) {
        if !keepsNothing { store.set(value, forKey: key) }
    }

    static var theme: Theme {
        get { Theme(rawValue: store.string(forKey: "theme") ?? "") ?? .system }
        set { write(newValue.rawValue, forKey: "theme") }
    }

    /// English unless Russian was chosen in Settings
    static var language: Strings.Language {
        get { Strings.Language(rawValue: store.string(forKey: "language") ?? "") ?? .english }
        set {
            write(newValue.rawValue, forKey: "language")
            // the menus macOS itself names (Edit, Window, Services) follow from the next launch
            write([newValue.code], forKey: "AppleLanguages")
        }
    }

    static var scheme: BubbleScheme {
        get { BubbleScheme(rawValue: store.string(forKey: "scheme") ?? "") ?? .ocean }
        set { write(newValue.rawValue, forKey: "scheme") }
    }

    /// The app opens where it was closed, not at the disk
    static var opensLastFolder: Bool {
        get { store.object(forKey: "opensLastFolder") == nil ? true : store.bool(forKey: "opensLastFolder") }
        set { write(newValue, forKey: "opensLastFolder") }
    }

    static var limitedMode: Bool {
        get { store.bool(forKey: "limitedMode") }
        set { write(newValue, forKey: "limitedMode") }
    }

    static var looksForDuplicates: Bool {
        get { store.object(forKey: "looksForDuplicates") == nil ? true : store.bool(forKey: "looksForDuplicates") }
        set { write(newValue, forKey: "looksForDuplicates") }
    }

    static var preselectSafe: Bool {
        get { store.bool(forKey: "preselectSafe") }
        set { write(newValue, forKey: "preselectSafe") }
    }

    /// Names "You usually remove these" was told to stop offering
    static var forgottenNames: Set<String> {
        get { Set(store.stringArray(forKey: "forgottenNames") ?? []) }
        set { write(newValue.sorted(), forKey: "forgottenNames") }
    }

    static var sort: SortMode {
        get { SortMode(rawValue: store.string(forKey: "sort") ?? "") ?? .size }
        set { write(newValue.rawValue, forKey: "sort") }
    }

    static var onboarding: Onboarding {
        get { Onboarding(rawValue: store.string(forKey: "onboarding") ?? "") ?? .unanswered }
        set { write(newValue.rawValue, forKey: "onboarding") }
    }

    /// Remove for good instead of moving to the Trash; the switch of the first removal dialog
    static var permanent: Bool {
        get { store.bool(forKey: "permanent") }
        set { write(newValue, forKey: "permanent") }
    }

    /// Changes on the disk show by themselves (FSEvents), also those made while the app was closed
    static var keepsFresh: Bool {
        get { store.object(forKey: "keepsFresh") == nil ? true : store.bool(forKey: "keepsFresh") }
        set { write(newValue, forKey: "keepsFresh") }
    }

    /// A whole-disk scan may start by itself (at launch, or when following the disk falls behind). Off: only Cmd-R
    /// and Cmd-Shift-R scan, the cached picture is shown and changed folders are read one by one
    static var refreshesAutomatically: Bool {
        get { store.bool(forKey: "refreshesAutomatically") }
        set { write(newValue, forKey: "refreshesAutomatically") }
    }

    static var showsList: Bool {
        get { store.bool(forKey: "showsList") }
        set { write(newValue, forKey: "showsList") }
    }

    static var showsActivity: Bool {
        get { store.bool(forKey: "showsActivity") }
        set { write(newValue, forKey: "showsActivity") }
    }

    /// The most memory the app lets itself take, bytes (Settings -> Advanced)
    static var memoryBudget: Int64 {
        get {
            let stored = Int64(store.integer(forKey: "memoryBudget"))
            return ResourcePolicy.budgets.contains(stored) ? stored : ResourcePolicy.defaultBudget
        }
        set { write(Int(newValue), forKey: "memoryBudget") }
    }

    /// The small readout of what the app itself uses, in the status line
    static var showsUsage: Bool {
        get { store.object(forKey: "showsUsage") == nil ? true : store.bool(forKey: "showsUsage") }
        set { write(newValue, forKey: "showsUsage") }
    }

    /// 0 means "half of the performance cores"
    static var threads: Int {
        get { store.integer(forKey: "threads") }
        set { write(newValue, forKey: "threads") }
    }

    static var bubbleLimit: Int {
        get { store.object(forKey: "bubbleLimit") == nil ? 250 : min(max(store.integer(forKey: "bubbleLimit"), 20), 1000) }
        set { write(newValue, forKey: "bubbleLimit") }
    }

    static var lastLocation: Location {
        get {
            guard let data = store.data(forKey: "lastLocation"),
                let location = try? JSONDecoder().decode(Location.self, from: data)
            else { return .disk }
            return location
        }
        set { write(try? JSONEncoder().encode(newValue), forKey: "lastLocation") }
    }

    static var effectiveThreads: Int { ResourcePolicy.threads(chosen: threads, performanceCores: performanceCores) }

    static var effectiveThreadsWhenAutomatic: Int { ResourcePolicy.defaultThreads(performanceCores: performanceCores) }

    /// The fast cores of this Mac. Half of them scan by default: the other half and the efficiency cores stay for
    /// everything else (docs/benchmarks.md, section 4)
    static var performanceCores: Int {
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) == 0, cores > 0 { return Int(cores) }
        return max(ProcessInfo.processInfo.activeProcessorCount / 2, 2)
    }
}

/// Reads the two tables of the bundle. A bare binary (swift run) has no bundle and speaks English, the keys
@MainActor
enum Localization {
    static func load() {
        for language in Strings.Language.allCases {
            guard let file = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language.code),
                let data = try? Data(contentsOf: file), let table = Strings.parse(data)
            else { continue }
            Strings.load(table, for: language)
        }
    }
}

/// Flags the app understands on its command line (the launcher passes them through)
struct LaunchOptions {
    /// Scan this folder instead of the boot disk; no cache, no questions
    var root: String?
    /// `oh-my-bubbles <folder>`: the folder is the first bubble, the way the disk is (owner request R26)
    var startsAtRoot = false
    /// `oh-my-bubbles <file>`: one bubble of that file, nothing to open
    var rootFile: String?
    /// `oh-my-bubbles <something else>`: the text as typed; the app shows the disk and says so
    var badArgument: String?
    /// The path argument before it was looked at
    var given: String?
    /// Scan `root`, draw one frame, print the level as JSON and quit
    var smoke = false
    var output: String?
    /// With `root`: the folder below it to show first, for example "Users/me"
    var path: [String] = []
    /// Milestone 0: animate 10 000 circles and report frame times
    var benchCanvas = false
    /// Stretches every animation by this factor, to look at a transition frame by frame
    var slow: Double = 1
    /// Stops every animation at this part of its way (0...1), to look at one moment of a transition
    var freeze: Double?
    /// Prints what the first picture is (one JSON line) and quits: the check of `oh-my-bubbles <path>`
    var printStart = false
    /// The remover logs what it would do and touches nothing
    var dryRun = false
    /// Quits by itself this many seconds after the launch, the way Cmd-Q does, and prints how long the quit took
    /// (the check of "quit at once")
    var quitAfter: Double?
    /// A memory limit of the app in MB for this run only, to see what it does at the limit without filling the memory
    var memoryLimitMB: Int?
    /// A made-up Trash folder instead of the real one (checks of the app on a made-up folder)
    var trashRoot: String?
    /// Opens one piece of the removal UI right after the scan, as a dry run: dialog1, dialog2, toast, info, fit (the Fit to Bubble command).
    /// `remove` (only with `--root` and `--trash-root`) really removes the biggest item of the made-up folder,
    /// puts it back and reports both pictures as JSON: the smoke check of the whole removal path.
    /// `select` shows a selection with a partly selected folder and the keyboard focus; `select-remove` removes
    /// such a selection and puts it back, reported as JSON
    var demo: String?

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var index = 1
        func value() -> String? {
            index += 1
            return index < arguments.count ? arguments[index] : nil
        }
        while index < arguments.count {
            switch arguments[index] {
            case "--root": options.root = value()
            case "--smoke":
                options.smoke = true
                options.root = value()
            case "--out": options.output = value()
            case "--path": options.path = (value() ?? "").split(separator: "/").map(String.init)
            case "--bench-canvas": options.benchCanvas = true
            case "--slow": options.slow = max(Double(value() ?? "") ?? 1, 0.1)
            case "--freeze": options.freeze = Double(value() ?? "").map { min(max($0, 0), 1) }
            case "--dry-run": options.dryRun = true
            case "--open": options.given = value()
            case "--report-start": options.printStart = true
            case "--quit-after": options.quitAfter = Double(value() ?? "")
            case "--memory-limit-mb": options.memoryLimitMB = Int(value() ?? "")
            case "--trash-root": options.trashRoot = value().map(absolute)
            case "--demo":
                options.demo = value()
                options.dryRun = options.demo != "remove" && options.demo != "select-remove" && options.demo != "removed"
            default:
                let argument = arguments[index]
                // how the launcher and Scan Folder hand a path over, in one word. AppKit reads the arguments in pairs
                // ("-key value") and takes a word left without a pair for a document to open: then no window comes
                // up at all. One word that starts with a dash is never such a document, wherever it stands
                if argument.hasPrefix("--open=") {
                    options.given = String(argument.dropFirst("--open=".count))
                    index += 1
                    continue
                }
                if argument.hasPrefix("-") {
                    // a setting given the AppKit way ("-theme dark"): its value is not a folder
                    if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("-") { index += 1 }
                } else if options.given == nil {
                    // `oh-my-bubbles ~/Downloads`: that folder instead of the disk
                    options.given = argument
                }
            }
            index += 1
        }
        options.root = options.root.map(absolute)
        if let given = options.given, options.root == nil {
            let files = FileManager.default
            let target = LaunchTarget.resolve(given, from: files.currentDirectoryPath, home: NSHomeDirectory()) { path in
                var folder: ObjCBool = false
                guard files.fileExists(atPath: path, isDirectory: &folder) else { return nil }
                return folder.boolValue ? .folder : .file
            }
            // a link shows what it points to, under its real path
            func real(_ path: String) -> String { URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false) }
            switch target {
            case .folder(let path):
                options.root = absolute(real(path))
                options.startsAtRoot = true
            case .file(let path): options.rootFile = absolute(real(path))
            case .invalid(let text): options.badArgument = text
            }
        }
        return options
    }

    /// Only paths the user passes resolve from the current folder
    private static func absolute(_ given: String) -> String {
        let path = URL(filePath: given).standardizedFileURL.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
