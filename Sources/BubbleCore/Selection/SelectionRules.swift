/// What is selected, as a small set of rules: "this path is in" or "this path is out". An item's state comes from
/// the nearest rule on its way up; no rule means not selected. Selecting a folder is one rule, so its children are
/// selected without being touched, and unchecking one child is one more rule.
/// Paths are components below the scan root: they survive navigation and rescans
public struct SelectionRules: Sendable, Equatable {
    public enum State: Sendable { case none, partial, selected }

    /// What was known about the item when its rule was made
    public struct Info: Sendable, Equatable {
        public var size: Int64
        public var fileID: UInt64
        public var flags: NodeFlags

        public init(size: Int64, fileID: UInt64 = 0, flags: NodeFlags = []) {
            self.size = size
            self.fileID = fileID
            self.flags = flags
        }
    }

    public struct Rule: Sendable, Equatable {
        public var included: Bool
        public var info: Info
    }

    /// Kept in normal form: every rule says the opposite of what its path would inherit
    public private(set) var rules: [[String]: Rule] = [:]

    /// A file picked because it has a twin: what the duplicate search saw of it and of the copy that stays
    public struct Copy: Sendable, Equatable {
        public var file: DuplicateFile
        public var kept: DuplicateFile
    }

    /// The picks made by "Select the others", by path. They outlive a folder taking over the rules of its children
    public private(set) var copies: [[String]: Copy] = [:]

    public init() {}

    public var isEmpty: Bool { rules.isEmpty }

    /// Is `path` in, by its own rule or the nearest one above
    public func isIncluded(_ path: [String]) -> Bool {
        var current = path[...]
        while true {
            if let rule = rules[Array(current)] { return rule.included }
            guard !current.isEmpty else { return false }
            current = current.dropLast()
        }
    }

    private func hasRules(below path: [String]) -> Bool {
        rules.keys.contains { $0.count > path.count && $0.starts(with: path) }
    }

    /// Selected, not selected, or partly: something below says otherwise
    public func state(of path: [String]) -> State {
        if hasRules(below: path) { return .partial }
        return isIncluded(path) ? .selected : .none
    }

    /// Puts `path` and everything below it in or out
    public mutating func set(_ path: [String], included: Bool, info: Info) {
        guard !path.isEmpty else { return }
        for key in rules.keys where key.count > path.count && key.starts(with: path) { rules[key] = nil }
        rules[path] = nil
        if !included { copies = copies.filter { !$0.key.starts(with: path) } }
        if isIncluded(Array(path.dropLast())) != included { rules[path] = Rule(included: included, info: info) }
    }

    /// A fully selected item is deselected; anything else becomes selected
    public mutating func toggle(_ path: [String], info: Info) {
        set(path, included: state(of: path) != .selected, info: info)
    }

    public mutating func clear() {
        rules = [:]
        copies = [:]
    }

    /// "Select the others": the copy that stays goes out first (an earlier pick or its folder may have it in), then
    /// the other copies go in
    public mutating func pick(_ others: [(file: DuplicateFile, info: Info)], keeping kept: DuplicateFile, info: Info) {
        set(kept.path, included: false, info: info)
        for (file, info) in others where file.path != kept.path {
            set(file.path, included: true, info: info)
            copies[file.path] = Copy(file: file, kept: kept)
        }
    }

    /// Files that must still be what the duplicate search saw when `path` is removed: the picked copies at or below
    /// it, and the copies that stay for them. A copy that stays and was selected by hand later is not asked for
    public func mustBeUnchanged(toRemove path: [String]) -> [DuplicateFile] {
        var result: [DuplicateFile] = []
        for (key, copy) in copies.sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) where key.starts(with: path) && isIncluded(key) {
            result.append(copy.file)
            if !isIncluded(copy.kept.path), !result.contains(copy.kept) { result.append(copy.kept) }
        }
        return result
    }

    /// When every child of a folder carries the same rule, the folder takes it over: checking the children one by
    /// one ends with the folder selected. `childCount` is nil when the number of children is not known
    public mutating func tidy(childCount: ([String]) -> Int?, info: ([String]) -> Info?) {
        var changed = true
        while changed {
            changed = false
            var byParent: [[String]: [[String]]] = [:]
            for key in rules.keys { byParent[Array(key.dropLast()), default: []].append(key) }
            for (parent, children) in byParent where !parent.isEmpty {
                guard let count = childCount(parent), count == children.count, count > 0,
                    let first = rules[children[0]]?.included,
                    children.allSatisfy({ rules[$0]?.included == first && !hasRules(below: $0) }),
                    let parentInfo = info(parent)
                else { continue }
                set(parent, included: first, info: parentInfo)
                changed = true
                break
            }
        }
    }

    /// The picks, biggest first: every "in" rule (also one made again inside something taken out)
    public var roots: [(path: [String], info: Info)] {
        rules.filter { $0.value.included && !isIncluded(Array($0.key.dropLast())) }
            .map { ($0.key, $0.value.info) }
            .sorted { $0.1.size != $1.1.size ? $0.1.size > $1.1.size : $0.0.lexicographicallyPrecedes($1.0) }
    }

    /// Paths taken out again below `path`
    public func exclusions(below path: [String]) -> [[String]] {
        rules.filter { !$0.value.included && $0.key.count > path.count && $0.key.starts(with: path) }.map(\.key)
            .sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// Bytes on disk of everything selected: what is in, minus what was taken out again below it
    public var total: Int64 {
        rules.values.reduce(0) { $0 + ($1.included ? $1.info.size : -$1.info.size) }
    }

    /// After a rescan: fresh sizes and ids; rules whose item is gone are dropped
    public mutating func refresh(_ lookup: ([String]) -> Info?) {
        for key in rules.keys.sorted(by: { $0.count < $1.count }) {
            guard rules[key] != nil else { continue }
            if let info = lookup(key) {
                rules[key]?.info = info
            } else {
                for below in rules.keys where below.starts(with: key) { rules[below] = nil }
            }
        }
        // what the search saw stays as it was: a copy that changed since then must be noticed at the removal
        copies = copies.filter { isIncluded($0.key) && lookup($0.key) != nil }
    }

    /// The exact list to remove. A fully selected item goes whole; a partly selected folder stays and gives its
    /// selected children instead, found through `children` (names inside a folder, read from the disk right then)
    public func plan(children: ([String]) -> [String]) -> [[String]] {
        var result: [[String]] = []
        func walk(_ path: [String]) {
            guard hasRules(below: path) else {
                if isIncluded(path) { result.append(path) }
                return
            }
            for name in children(path).sorted() { walk(path + [name]) }
        }
        let tops = rules.keys.filter { key in !rules.keys.contains { $0.count < key.count && key.starts(with: $0) } }
        for top in tops.sorted(by: { $0.lexicographicallyPrecedes($1) }) { walk(top) }
        return result
    }
}
