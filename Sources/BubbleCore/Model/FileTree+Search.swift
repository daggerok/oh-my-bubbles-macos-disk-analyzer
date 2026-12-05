import Foundation

extension FileTree {
    /// Items below `start` whose name contains `text` (case and accents ignored), biggest first, at most `limit`.
    /// Files folded into "smaller items" are not records of the tree and are not found
    public func search(_ text: String, under start: UInt32 = 0, limit: Int = 100, cancelled: () -> Bool = { false }) -> [UInt32] {
        let needle = text.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty, Int(start) < count else { return [] }
        var found: [UInt32] = []
        var stack = [start]
        var visited = 0
        while let node = stack.popLast() {
            visited += 1
            if visited % 4096 == 0, cancelled() { return [] }
            for child in children(of: node) {
                if name(of: child).range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil { found.append(child) }
                if flags(of: child).contains(.directory) { stack.append(child) }
            }
        }
        return Array(found.sorted { size[Int($0)] != size[Int($1)] ? size[Int($0)] > size[Int($1)] : $0 < $1 }.prefix(limit))
    }
}
