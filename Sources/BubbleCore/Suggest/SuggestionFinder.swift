/// One thing the app suggests to remove
public struct Suggestion: Sendable, Equatable, Identifiable {
    public var kind: SuggestionKind
    /// Below the scan root
    public var path: [String]
    public var node: UInt32
    public var size: Int64
    /// How many times things with this name were removed (kind `usual`)
    public var times: Int = 0

    public var id: String { path.joined(separator: "/") }
    public var tier: SuggestionTier { SuggestionCatalog.text(for: kind).tier }
}

public struct RunningApp: Sendable, Equatable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// A name the user removed at least twice
public struct UsualName: Sendable, Equatable {
    public var name: String
    public var times: Int

    public init(name: String, times: Int) {
        self.name = name
        self.times = times
    }
}

public struct SuggestionContext: Sendable {
    /// The home folder below the scan root, for example ["Users", "me"]
    public var home: [String]
    /// Seconds since 1970
    public var now: UInt32
    public var running: [RunningApp] = []
    public var usual: [UsualName] = []
    /// Smaller things are not worth a row
    public var minSize: Int64 = 20 << 20
    /// A project nobody touched for this long is "old"
    public var staleSeconds: UInt32 = 30 * 86400

    public init(home: [String], now: UInt32) {
        self.home = home
        self.now = now
    }
}

/// The built-in rules. Pure: a scanned tree and what is running in, the list out. Nothing here removes anything
public enum SuggestionFinder {
    static let buildNames: Set<String> = ["node_modules", "target", ".build", "dist", ".parcel-cache", "DerivedData"]

    public static func find(in tree: FileTree, context: SuggestionContext) -> [Suggestion] {
        var found: [Suggestion] = []
        let homeNode = tree.resolve(context.home)
        guard homeNode.matched == context.home.count, tree.count > 0 else { return [] }
        let home = homeNode.node

        func node(_ parts: [String], from start: UInt32 = home) -> UInt32? {
            var current = start
            for part in parts {
                guard let next = tree.child(of: current, named: part) else { return nil }
                current = next
            }
            return current
        }
        func add(_ kind: SuggestionKind, _ target: UInt32, min: Int64? = nil, times: Int = 0) {
            let size = tree.size[Int(target)]
            guard size >= (min ?? context.minSize), target != 0 else { return }
            found.append(Suggestion(kind: kind, path: tree.components(of: target), node: target, size: size, times: times))
        }
        func folders(of parent: UInt32) -> [UInt32] {
            tree.children(of: parent).filter { tree.flags(of: $0).contains(.directory) && !tree.flags(of: $0).contains(.aggregate) }
        }
        // in Int64: a file dated past 2106 carries the largest UInt32, and adding to it would trap
        func untouched(since time: UInt32) -> Bool {
            time > 0 && Int64(time) + Int64(context.staleSeconds) < Int64(context.now)
        }

        func old(_ target: UInt32) -> Bool {
            untouched(since: tree.mtime[Int(target)])
        }

        // fixed places of the home folder
        if let derived = node(["Library", "Developer", "Xcode", "DerivedData"]) { add(.xcodeDerivedData, derived) }
        if let support = node(["Library", "Developer", "Xcode", "iOS DeviceSupport"]) {
            // the set of the newest iOS is the one in use
            let sets = folders(of: support).sorted { tree.mtime[Int($0)] > tree.mtime[Int($1)] }
            for set in sets.dropFirst() { add(.deviceSupport, set) }
        }
        if let devices = node(["Library", "Developer", "CoreSimulator", "Devices"]) { add(.simulators, devices) }
        if let maven = node([".m2"]) {
            for child in folders(of: maven) {
                let name = tree.name(of: child)
                if name == "repository" { add(.mavenRepository, child) } else if name.hasPrefix("repository-") { add(.mavenCopies, child) }
            }
        }
        if let gradle = node([".gradle"]) { add(.gradle, node(["caches"], from: gradle) ?? gradle) }
        if let docker = node(["Library", "Containers", "com.docker.docker", "Data", "vms", "0", "data", "Docker.raw"]),
            !isRunning("com.docker.docker", context.running), old(docker) {
            add(.dockerDisk, docker)
        }
        if let podman = node([".local", "share", "containers"]) { add(.podman, podman) }
        // Jan keeps chats and assistants next to its models: only the model folders come back by a download
        let jan = ["Library", "Application Support", "Jan", "data"]
        for models in [[".cache", "huggingface"], [".ollama", "models"], jan + ["llamacpp", "models"], jan + ["mlx", "models"]] {
            if let target = node(models) { add(.aiModels, target) }
        }
        if let trash = node([".Trash"]) { add(.trash, trash, min: 1 << 20) }
        if let downloads = node(["Downloads"]) {
            for child in tree.children(of: downloads) where !tree.flags(of: child).contains(.aggregate) {
                let name = tree.name(of: child).lowercased()
                guard name.hasSuffix(".dmg") || name.hasSuffix(".pkg") || name.hasSuffix(".zip"), old(child) else { continue }
                add(.oldDownloads, child, min: 1 << 20)
            }
        }

        // older versions of JetBrains apps: the newest version of each product stays
        var oldVersions = Set<UInt32>()
        for base in [["Library", "Caches", "JetBrains"], ["Library", "Application Support", "JetBrains"], ["Library", "Logs", "JetBrains"]] {
            guard let folder = node(base) else { continue }
            var newest: [String: [Int]] = [:]
            let versions = folders(of: folder).compactMap { child -> (UInt32, String, [Int])? in
                guard let parsed = productVersion(tree.name(of: child)) else { return nil }
                return (child, parsed.product, parsed.version)
            }
            for (_, product, version) in versions where newest[product].map({ version.lexicographicallyPrecedes($0) }) != true {
                newest[product] = version
            }
            for (child, product, version) in versions where newest[product] != version {
                oldVersions.insert(child)
                add(.oldIDE, child)
            }
        }

        // caches of apps that are not running; never the cache of a running app
        if let caches = node(["Library", "Caches"]) {
            for child in folders(of: caches) {
                let name = tree.name(of: child)
                if name == "Homebrew" {
                    add(.homebrewCache, child)
                } else if name == "JetBrains" {
                    // one folder per version of each app: the old ones are listed above, the current ones only when
                    // no JetBrains app runs
                    guard !isRunning("JetBrains", context.running) else { continue }
                    for version in folders(of: child) where !oldVersions.contains(version) { add(.appCache, version) }
                } else if !isRunning(name, context.running) {
                    add(.appCache, child)
                }
            }
        }

        // copies a browser made of itself, under /private/var/folders/xx/yyyy/X
        if let temporary = node(["private", "var", "folders"], from: 0) {
            for first in folders(of: temporary) {
                for second in folders(of: first) {
                    guard let holder = tree.child(of: second, named: "X") else { continue }
                    for clone in folders(of: holder) {
                        let name = tree.name(of: clone)
                        guard name.hasSuffix(".code_sign_clone") else { continue }
                        if !isRunning(String(name.dropLast(".code_sign_clone".count)), context.running) { add(.codeSignClone, clone) }
                    }
                }
            }
        }

        // the project is as fresh as the newest thing anywhere in it that is not a build folder: an edit deep inside
        // does not change the date of the folders above it
        var freshness: [UInt32: UInt32] = [:]
        func newestInside(_ folder: UInt32) -> UInt32 {
            if let known = freshness[folder] { return known }
            var order = [folder]
            var head = 0
            while head < order.count {
                for child in tree.children(of: order[head])
                where tree.flags(of: child).contains(.directory) && !buildNames.contains(tree.name(of: child)) && freshness[child] == nil {
                    order.append(child)
                }
                head += 1
            }
            // deepest first, so every folder below is known already
            for current in order.reversed() {
                var newest: UInt32 = 0
                for child in tree.children(of: current) where !buildNames.contains(tree.name(of: child)) {
                    newest = max(newest, tree.mtime[Int(child)], freshness[child] ?? 0)
                }
                freshness[current] = newest
            }
            return freshness[folder] ?? 0
        }

        // build folders of projects nobody touched for a month, and names the user usually removes
        let usual = Dictionary(context.usual.map { ($0.name, $0.times) }, uniquingKeysWith: max)
        var stack: [(UInt32, Int)] = folders(of: home)
            .filter { !["Library", "Applications", "Pictures", "Music", "Movies"].contains(tree.name(of: $0)) && !tree.name(of: $0).hasPrefix(".") }
            .map { ($0, 1) }
        while let (folder, depth) = stack.popLast() {
            guard !tree.flags(of: folder).contains(.package) else { continue }
            let children = tree.children(of: folder)
            let stale = untouched(since: newestInside(folder))
            for child in children where !tree.flags(of: child).contains(.aggregate) {
                let name = tree.name(of: child)
                let isFolder = tree.flags(of: child).contains(.directory)
                if isFolder, buildNames.contains(name) {
                    if stale, let kind = buildKind(name, child, tree) { add(kind, child) }
                    continue
                }
                if let times = usual[name] {
                    add(.usual, child, min: 1 << 20, times: times)
                    continue
                }
                if isFolder, depth < 8, !name.hasPrefix(".") { stack.append((child, depth + 1)) }
            }
        }

        // nothing twice: what lies inside another suggestion is covered by it
        let paths = Set(found.map(\.path))
        found.removeAll { item in
            var prefix = item.path
            while !prefix.isEmpty {
                prefix.removeLast()
                if paths.contains(prefix) { return true }
            }
            return false
        }
        return found.sorted {
            if $0.tier != $1.tier { return $0.tier < $1.tier }
            return $0.size != $1.size ? $0.size > $1.size : $0.id < $1.id
        }
    }

    /// A folder called `target` or `dist` can be anything: it is a build folder only when it looks like one
    static func buildKind(_ name: String, _ folder: UInt32, _ tree: FileTree) -> SuggestionKind? {
        func has(_ names: [String], in parent: UInt32) -> Bool { names.contains { tree.child(of: parent, named: $0) != nil } }
        let project = tree.parent[Int(folder)]
        switch name {
        case "node_modules": return .nodeModules
        case ".parcel-cache": return .parcelCache
        case "DerivedData": return .projectDerivedData
        case ".build": return has(["debug", "release", "checkouts", "arm64-apple-macosx", "x86_64-apple-macosx", "artifacts"], in: folder) ? .swiftBuild : nil
        case "target": return has(["classes", "debug", "release", "test-classes", "streams", "maven-status", "generated-sources"], in: folder) || tree.children(of: folder).contains { tree.name(of: $0).hasPrefix("scala-") } ? .mavenTarget : nil
        case "dist": return has(["node_modules", "src"], in: project) ? .dist : nil
        default: return nil
        }
    }

    /// Does this cache folder belong to an app that runs now. Folders are named after the bundle id
    /// ("com.spotify.client"), the maker ("Google", "JetBrains") or the app ("Firefox")
    public static func isRunning(_ cacheName: String, _ running: [RunningApp]) -> Bool {
        let name = cacheName.lowercased()
        guard !name.isEmpty else { return false }
        for app in running {
            let id = app.bundleID.lowercased(), title = app.name.lowercased()
            if id.isEmpty && title.isEmpty { continue }
            if !id.isEmpty, id == name || name.hasPrefix(id + ".") || id.hasPrefix(name + ".") { return true }
            if id.split(separator: ".").contains(where: { $0 == name }) { return true }
            if !title.isEmpty, title == name || name.split(separator: ".").contains(where: { $0 == title }) { return true }
            if !title.isEmpty, title.split(separator: " ").contains(where: { $0 == name }) { return true }
        }
        return false
    }

    /// "IntelliJIdea2024.3" -> ("IntelliJIdea", [2024, 3])
    static func productVersion(_ name: String) -> (product: String, version: [Int])? {
        guard let first = name.firstIndex(where: \.isNumber), first != name.startIndex else { return nil }
        let version = name[first...].split(separator: ".").map { Int($0) }
        guard !version.isEmpty, !version.contains(nil) else { return nil }
        return (String(name[..<first]), version.compactMap { $0 })
    }

    /// Names removed at least twice (not put back), from the removal log: (path, was it put back)
    public static func usualNames(removed: [(path: String, undone: Bool)], forgotten: Set<String> = []) -> [UsualName] {
        var paths: [String: Set<String>] = [:]
        for item in removed where !item.undone {
            guard let name = item.path.split(separator: "/").last.map(String.init), !name.isEmpty, !forgotten.contains(name) else { continue }
            paths[name, default: []].insert(item.path)
        }
        return paths.filter { $0.value.count >= 2 }.map { UsualName(name: $0.key, times: $0.value.count) }
            .sorted { $0.times != $1.times ? $0.times > $1.times : $0.name < $1.name }
    }
}
