import Testing
@testable import BubbleCore

private let MB: Int64 = 1 << 20
private let day: UInt32 = 86400
private let now: UInt32 = 1_800_000_000
private let fresh = now - 2 * day
private let stale = now - 90 * day

/// A made-up disk for the rules: folders and files with a size and a time
indirect enum Item {
    case folder(String, UInt32, [Item])
    case file(String, Int64, UInt32)

    static func old(_ name: String, _ children: [Item]) -> Item { .folder(name, stale, children) }
    static func new(_ name: String, _ children: [Item]) -> Item { .folder(name, fresh, children) }
    static func data(_ megabytes: Int64, _ time: UInt32 = stale) -> Item { .file("data.bin", megabytes * MB, time) }
}

func tree(_ items: [Item]) -> FileTree {
    var builder = TreeBuilder(tree: FileTree(rootPath: "/", rootName: "disk"))
    var nextID: UInt64 = 100
    var queue: [(UInt32, [Item])] = [(0, items)]
    while !queue.isEmpty {
        let (node, children) = queue.removeFirst()
        var batch = DirectoryBatch()
        var folders: [[Item]] = []
        for child in children {
            var entry = RawEntry()
            nextID += 1
            entry.fileID = nextID
            entry.linkID = nextID
            switch child {
            case .folder(let name, let time, let inside):
                entry.kind = .directory
                entry.mtime = time
                batch.append(entry, name: name)
                folders.append(inside)
            case .file(let name, let size, let time):
                entry.allocated = size
                entry.logical = size
                entry.mtime = time
                batch.append(entry, name: name)
            }
        }
        let descents = builder.commit(directory: node, batch: batch)
        for (descent, inside) in zip(descents, folders) { queue.append((descent.node, inside)) }
    }
    builder.finish(at: Int64(now))
    return builder.tree
}

private func context(running: [RunningApp] = [], usual: [UsualName] = []) -> SuggestionContext {
    var context = SuggestionContext(home: ["Users", "me"], now: now)
    context.running = running
    context.usual = usual
    return context
}

private func home(_ items: [Item]) -> FileTree { tree([.new("Users", [.new("me", items)])]) }

private func found(_ tree: FileTree, _ context: SuggestionContext = context()) -> [String: SuggestionKind] {
    Dictionary(uniqueKeysWithValues: SuggestionFinder.find(in: tree, context: context).map { ($0.path.dropFirst(2).joined(separator: "/"), $0.kind) })
}

@Suite("Suggestion rules")
struct SuggestionRuleTests {
    @Test("of Jan only the models are offered, never the chats next to them")
    func janModels() {
        let disk = home([
            .old("Library", [.old("Application Support", [.old("Jan", [.old("data", [
                .old("llamacpp", [.old("models", [.data(300)]), .old("backends", [.data(200)])]),
                .old("mlx", [.old("models", [.data(300)])]),
                .old("threads", [.data(200)]), .old("assistants", [.data(200)]),
            ])])])]),
            .old("jan", [.old("threads", [.data(300)])]),
        ])
        let models = found(disk).filter { $0.value == .aiModels }.keys.sorted()
        #expect(models == ["Library/Application Support/Jan/data/llamacpp/models", "Library/Application Support/Jan/data/mlx/models"])
    }

    @Test("build folders are offered only in projects nobody touched for a month")
    func projects() {
        let disk = home([
            .new("code", [
                .old("oldweb", [.old("node_modules", [.data(80)]), .old("src", [.data(2)]), .old("dist", [.data(30)]), .old(".parcel-cache", [.data(40)])]),
                .new("liveweb", [.new("node_modules", [.data(80, fresh)]), .new("src", [.data(2, fresh)])]),
                .old("oldjava", [.old("target", [.old("classes", [.data(50)])]), .old("src", [.data(2)])]),
                .old("oldswift", [.old(".build", [.old("debug", [.data(60)])]), .old("Sources", [.data(2)])]),
                // touched yesterday, but the build folder itself is old: still a live project
                .old("halflive", [.old("node_modules", [.data(80)]), .new("src", [.data(2, fresh)])]),
            ]),
        ])
        #expect(found(disk) == [
            "code/oldweb/node_modules": .nodeModules, "code/oldweb/dist": .dist, "code/oldweb/.parcel-cache": .parcelCache,
            "code/oldjava/target": .mavenTarget, "code/oldswift/.build": .swiftBuild,
        ])
    }

    @Test("a folder that only shares the name of a build folder is left alone")
    func lookalikes() {
        let disk = home([
            .old("shooting", [.old("target", [.old("photos", [.data(90)])]), .old("notes", [.data(1)])]),
            .old("music", [.old("dist", [.data(90)]), .old("takes", [.data(1)])]),
            .old("misc", [.old(".build", [.old("stuff", [.data(90)])])]),
        ])
        #expect(found(disk).isEmpty)
    }

    @Test("small things are not worth a row")
    func small() {
        #expect(found(home([.old("p", [.old("node_modules", [.data(5)]), .old("src", [.data(1)])])])).isEmpty)
    }

    @Test("the cache of a running app is never offered")
    func caches() {
        let disk = home([
            .new("Library", [.new("Caches", [
                .new("com.spotify.client", [.data(300)]), .new("Google", [.new("Chrome", [.data(400)])]),
                .new("Homebrew", [.data(500)]), .new("Firefox", [.data(100)]),
                .new("JetBrains", [.new("IntelliJIdea2024.3", [.data(200)]), .new("IntelliJIdea2023.1", [.data(150)])]),
            ])]),
        ])
        let quiet = found(disk)
        #expect(quiet["Library/Caches/com.spotify.client"] == .appCache)
        #expect(quiet["Library/Caches/Google"] == .appCache)
        #expect(quiet["Library/Caches/Homebrew"] == .homebrewCache)
        #expect(quiet["Library/Caches/JetBrains/IntelliJIdea2024.3"] == .appCache)
        #expect(quiet["Library/Caches/JetBrains/IntelliJIdea2023.1"] == .oldIDE)

        let busy = found(disk, context(running: [
            RunningApp(bundleID: "com.spotify.client", name: "Spotify"), RunningApp(bundleID: "com.google.Chrome", name: "Google Chrome"),
            RunningApp(bundleID: "org.mozilla.firefox", name: "Firefox"), RunningApp(bundleID: "com.jetbrains.intellij", name: "IntelliJ IDEA"),
        ]))
        #expect(busy["Library/Caches/com.spotify.client"] == nil)
        #expect(busy["Library/Caches/Google"] == nil)
        #expect(busy["Library/Caches/Firefox"] == nil)
        #expect(busy["Library/Caches/JetBrains/IntelliJIdea2024.3"] == nil)
        // an older version is not the one that runs; Homebrew is not an app
        #expect(busy["Library/Caches/JetBrains/IntelliJIdea2023.1"] == .oldIDE)
        #expect(busy["Library/Caches/Homebrew"] == .homebrewCache)
    }

    @Test("who is running", arguments: [
        ("com.apple.Safari", "com.apple.Safari", "Safari", true), ("com.apple.Safari.SafeBrowsing", "com.apple.Safari", "Safari", true),
        ("Google", "com.google.Chrome", "Google Chrome", true), ("JetBrains", "com.jetbrains.intellij", "IntelliJ IDEA", true),
        ("Firefox", "org.mozilla.firefox", "Firefox", true), ("Yarn", "com.apple.Terminal", "Terminal", false),
        ("com.apple.SafariX", "com.apple.Safari", "Safari", false), ("pip", "com.googlecode.iterm2", "iTerm2", false),
    ])
    func running(name: String, id: String, title: String, expected: Bool) {
        #expect(SuggestionFinder.isRunning(name, [RunningApp(bundleID: id, name: title)]) == expected)
    }

    @Test("tools and their costly folders")
    func tools() {
        let disk = home([
            .new(".m2", [.new("repository", [.data(900)]), .new("repository-review-1", [.data(800)]), .new("repository-review-2", [.data(700)])]),
            .new(".gradle", [.new("caches", [.data(600)]), .new("wrapper", [.data(100)])]),
            .new(".cache", [.new("huggingface", [.data(5000)])]),
            .new(".local", [.new("share", [.new("containers", [.data(3000)])])]),
            .new(".Trash", [.data(40)]),
            .new("Library", [
                .new("Developer", [
                    .new("Xcode", [
                        .new("DerivedData", [.data(2000)]),
                        .new("iOS DeviceSupport", [.folder("18.1", now - 5 * day, [.data(300)]), .folder("17.0", stale, [.data(300)])]),
                    ]),
                    .new("CoreSimulator", [.new("Devices", [.data(4000)])]),
                ]),
                .new("Application Support", [.new("JetBrains", [.new("GoLand2024.1", [.data(30)]), .new("GoLand2025.2", [.data(30)])])]),
            ]),
        ])
        let all = found(disk)
        #expect(all[".m2/repository"] == .mavenRepository)
        #expect(all[".m2/repository-review-1"] == .mavenCopies && all[".m2/repository-review-2"] == .mavenCopies)
        #expect(all[".gradle/caches"] == .gradle && all[".gradle"] == nil)
        #expect(all[".cache/huggingface"] == .aiModels)
        #expect(all[".local/share/containers"] == .podman)
        #expect(all[".Trash"] == .trash)
        #expect(all["Library/Developer/Xcode/DerivedData"] == .xcodeDerivedData)
        #expect(all["Library/Developer/Xcode/iOS DeviceSupport/17.0"] == .deviceSupport)
        #expect(all["Library/Developer/Xcode/iOS DeviceSupport/18.1"] == nil)
        #expect(all["Library/Developer/CoreSimulator/Devices"] == .simulators)
        #expect(all["Library/Application Support/JetBrains/GoLand2024.1"] == .oldIDE)
        #expect(all["Library/Application Support/JetBrains/GoLand2025.2"] == nil)
    }

    @Test("Docker's disk only when Docker is closed and the file is old")
    func docker() {
        func disk(_ time: UInt32) -> FileTree {
            home([.new("Library", [.new("Containers", [.new("com.docker.docker", [.new("Data", [.new("vms", [.new("0", [.new("data", [
                .file("Docker.raw", 9000 * MB, time),
            ])])])])])])])])
        }
        let path = "Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        #expect(found(disk(stale))[path] == .dockerDisk)
        #expect(found(disk(fresh))[path] == nil)
        #expect(found(disk(stale), context(running: [RunningApp(bundleID: "com.docker.docker", name: "Docker Desktop")]))[path] == nil)
    }

    @Test("old installers in Downloads are the user's own files")
    func downloads() {
        let disk = home([.new("Downloads", [
            .file("Xcode.dmg", 900 * MB, stale), .file("fresh.zip", 50 * MB, fresh), .file("tool.pkg", 30 * MB, stale),
            .file("holiday.mov", 800 * MB, stale),
        ])])
        let all = SuggestionFinder.find(in: disk, context: context())
        #expect(Set(all.map { $0.path.last! }) == ["Xcode.dmg", "tool.pkg"])
        #expect(all.allSatisfy { $0.tier == .checkFirst })
    }

    @Test("a file dated past 2106 counts as fresh and does not crash")
    func farDate() {
        let disk = home([
            .new("Downloads", [.file("Docker.dmg", 900 * MB, .max), .file("tool.pkg", 30 * MB, stale)]),
            .new("code", [.old("app", [.old("node_modules", [.data(50)]), .file("from-the-future", MB, .max)])]),
        ])
        #expect(Set(found(disk).keys) == ["Downloads/tool.pkg"])
    }

    @Test("an edit deep inside keeps the project fresh, a new file in a build folder does not")
    func deepEdit() {
        let disk = home([.new("code", [
            .old("live", [.old("node_modules", [.data(50)]), .old("src", [.old("deep", [.data(1, fresh)])])]),
            .old("dead", [.old("node_modules", [.data(50, fresh)]), .old("src", [.old("deep", [.data(1)])])]),
        ])])
        #expect(Set(found(disk).keys) == ["code/dead/node_modules"])
    }

    @Test("leftover browser copies, unless the browser runs")
    func clones() {
        let disk = tree([
            .new("Users", [.new("me", [])]),
            .new("private", [.new("var", [.new("folders", [.new("ab", [.new("cdef", [.new("X", [
                .old("com.google.Chrome.code_sign_clone", [.data(900)]), .old("other", [.data(900)]),
            ])])])])])]),
        ])
        let path = ["private", "var", "folders", "ab", "cdef", "X", "com.google.Chrome.code_sign_clone"]
        #expect(SuggestionFinder.find(in: disk, context: context()).map(\.path) == [path])
        let busy = context(running: [RunningApp(bundleID: "com.google.Chrome", name: "Google Chrome")])
        #expect(SuggestionFinder.find(in: disk, context: busy).isEmpty)
    }

    @Test("names the user removed twice are offered with the count, a forgotten name is not")
    func usual() {
        let log: [(path: String, undone: Bool)] = [
            ("/Users/me/a/renders", false), ("/Users/me/b/renders", false), ("/Users/me/c/renders", true),
            ("/Users/me/a/once", false), ("/Users/me/x/back", true), ("/Users/me/y/back", true),
            // the same path twice is one removal
            ("/Users/me/a/same", false), ("/Users/me/a/same", false),
        ]
        let names = SuggestionFinder.usualNames(removed: log)
        #expect(names == [UsualName(name: "renders", times: 2)])
        #expect(SuggestionFinder.usualNames(removed: log, forgotten: ["renders"]).isEmpty)

        let disk = home([.new("video", [.new("clip1", [.new("renders", [.data(70)])]), .new("clip2", [.new("renders", [.data(3)]), .new("other", [.data(90)])])])])
        let all = SuggestionFinder.find(in: disk, context: context(usual: names))
        #expect(all.map { $0.path.suffix(2).joined(separator: "/") } == ["clip1/renders", "clip2/renders"])
        #expect(all.allSatisfy { $0.kind == .usual && $0.times == 2 && $0.tier == .usual })
    }

    @Test("sorted by tier, then by size")
    func order() {
        let disk = home([
            .new(".m2", [.new("repository", [.data(900)]), .new("repository-copy", [.data(100)])]),
            .new("Library", [.new("Caches", [.new("big", [.data(500)]), .new("small", [.data(50)])])]),
        ])
        #expect(SuggestionFinder.find(in: disk, context: context()).map { $0.path.last! } == ["big", "repository-copy", "small", "repository"])
    }
}

@Suite("Suggestion texts")
struct SuggestionTextTests {
    @Test("every rule has plain words and a technical name")
    func complete() {
        for kind in SuggestionKind.allCases {
            let text = SuggestionCatalog.text(for: kind)
            #expect(text.title.count > 10, "\(kind)")
            #expect(text.reason.count > 10, "\(kind)")
            #expect(text.cost.count > 5, "\(kind)")
            #expect(!text.technical.isEmpty, "\(kind)")
            // the plain line must not lean on the technical word
            #expect(!text.title.lowercased().contains("cache"), "\(kind)")
        }
        for tier in SuggestionTier.allCases { #expect(!tier.title.isEmpty && !tier.subtitle.isEmpty) }
    }

    @Test("every protected kind has a plain reason and a technical one")
    func protected() {
        for kind in ProtectedKind.allCases {
            #expect(kind.plain.count > 10, "\(kind)")
            #expect(!kind.technical.isEmpty, "\(kind)")
        }
    }

    @Test("only what comes back by itself may be preselected")
    func tiers() {
        for kind in SuggestionKind.allCases where SuggestionCatalog.text(for: kind).tier == .safe {
            #expect(![.oldDownloads, .usual, .dockerDisk, .mavenRepository, .aiModels].contains(kind))
        }
        #expect(SuggestionCatalog.text(for: .oldDownloads).tier == .checkFirst)
        #expect(SuggestionCatalog.text(for: .dockerDisk).tier == .ifNeeded)
    }
}
