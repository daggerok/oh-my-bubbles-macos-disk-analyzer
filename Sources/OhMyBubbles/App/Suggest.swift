import AppKit
import BubbleCore
import BubbleScan

/// One row of the Suggestions panel: a suggestion of the rules with what the app knows about its place
struct SuggestionRow: Identifiable, Equatable, Sendable {
    let suggestion: Suggestion
    let text: SuggestionText
    let fileID: UInt64
    let flags: NodeFlags
    /// The path a person knows, for the second line
    let shownPath: String
    /// Set when the place is never removed by the app (the Trash): the row is a hint without a check box
    let blocked: String?

    var id: String { suggestion.id }
}

/// Suggestions: what the rules of BubbleCore find in the scanned tree. Nothing here removes anything: a checked
/// row goes into the normal selection and from there through the same two confirmations
extension AppState {
    /// The home folder below the scan root; nil when the scan does not hold it
    private var homeBelowRoot: [String]? {
        if options.demo == "suggest" { return ["Users", "me"] }
        let full = "/" + home
        if isBootDisk { return home.split(separator: "/").map(String.init) }
        guard ProtectionPolicy.isAt(full, rootPath) else { return nil }
        return String(full.dropFirst(rootPath.count)).split(separator: "/").map(String.init)
    }

    private var removalLog: RemovalLog { options.trashRoot.map { RemovalLog(folder: $0 + "-log") } ?? RemovalLog.standard() }

    /// Runs the rules over the picture on screen, off the main thread. Called after every scan and round of changes
    func findSuggestions() {
        suggestRun += 1
        let run = suggestRun
        guard let homePath = homeBelowRoot, let tree = readTree({ $0 }) else {
            suggestions = []
            return
        }
        var context = SuggestionContext(home: homePath, now: UInt32(Date().timeIntervalSince1970))
        // never the cache of an app that runs now
        context.running = NSWorkspace.shared.runningApplications.map {
            RunningApp(bundleID: $0.bundleIdentifier ?? "", name: $0.localizedName ?? "")
        }
        let log = removalLog
        let forgotten = Preferences.forgottenNames
        let policy = remover.policy
        let root = rootPath
        let firmlinks = self.firmlinks
        let base = context
        Task {
            let rows = await Task.detached { () -> [SuggestionRow] in
                var context = base
                let records = log.records()
                let undone = Set(records.filter { $0.kind == .undone }.map(\.batch))
                context.usual = SuggestionFinder.usualNames(
                    removed: records.filter { $0.kind == .removed }.map { ($0.original, undone.contains($0.batch)) }, forgotten: forgotten)
                return SuggestionFinder.find(in: tree, context: context).map { suggestion in
                    let item = tree.item(suggestion.node)
                    let full = PathDisplay.friendly(PathDisplay.join(root, suggestion.path), firmlinks: firmlinks)
                    var blocked: String?
                    if case .blocked(let kind) = policy.verdict(path: full, flags: item.flags) { blocked = kind.plain }
                    return SuggestionRow(
                        suggestion: suggestion, text: SuggestionCatalog.text(for: suggestion.kind), fileID: item.id, flags: item.flags,
                        shownPath: full, blocked: blocked)
                }
            }.value
            guard run == suggestRun else { return }
            suggestions = rows
        }
    }

    /// What can be freed by everything the panel lists (hints like the Trash included: it is space all the same)
    var suggestedBytes: Int64 { suggestions.reduce(0) { $0 + $1.suggestion.size } }

    func toggleSuggestions() {
        showsSuggestions.toggle()
        guard showsSuggestions else { return }
        showsDuplicates = false
        if preselectSafe {
            // only what comes back by itself, and only when the user asked for it in Settings
            for row in suggestions where row.suggestion.tier == .safe && row.blocked == nil && selection.state(of: row.suggestion.path) == .none {
                selection.set(row.suggestion.path, included: true, info: .init(size: row.suggestion.size, fileID: row.fileID, flags: row.flags))
            }
            selectionChanged()
        }
    }

    func isChecked(_ row: SuggestionRow) -> Bool { selection.state(of: row.suggestion.path) == .selected }

    /// The check box of a row: into the normal selection, or out of it
    func check(_ row: SuggestionRow, _ on: Bool) {
        guard row.blocked == nil else { return }
        selection.set(row.suggestion.path, included: on, info: .init(size: row.suggestion.size, fileID: row.fileID, flags: row.flags))
        selectionChanged()
    }

    /// Shows the thing among its neighbours with the keyboard ring on it
    func reveal(_ row: SuggestionRow) {
        jump(to: row.suggestion.path)
        setFocus(level.items.first { $0.name == row.suggestion.path.last }?.id)
    }

    /// "You usually remove these" stops offering this name
    func forget(_ row: SuggestionRow) {
        guard let name = row.suggestion.path.last else { return }
        Preferences.forgottenNames.insert(name)
        findSuggestions()
    }
}
