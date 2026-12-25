import Testing
@testable import BubbleCore

@Suite("oh-my-bubbles <path>")
struct LaunchTargetTests {
    private let disk: [String: LaunchTarget.Kind] = [
        "/Users/sam/Downloads": .folder, "/Users/sam/Downloads/film.mov": .file, "/Users/sam": .folder, "/": .folder,
    ]
    private func resolve(_ given: String, from folder: String = "/Users/sam/Downloads") -> LaunchTarget {
        LaunchTarget.resolve(given, from: folder, home: "/Users/sam") { disk[$0] }
    }

    @Test("a folder becomes the first bubble, typed any way")
    func folder() {
        #expect(resolve("/Users/sam/Downloads") == .folder("/Users/sam/Downloads"))
        #expect(resolve("/Users/sam/Downloads/") == .folder("/Users/sam/Downloads"))
        #expect(resolve("~/Downloads") == .folder("/Users/sam/Downloads"))
        #expect(resolve("~") == .folder("/Users/sam"))
        #expect(resolve(".") == .folder("/Users/sam/Downloads"))
        #expect(resolve("..") == .folder("/Users/sam"))
        #expect(resolve("Downloads", from: "/Users/sam") == .folder("/Users/sam/Downloads"))
        #expect(resolve("../../..", from: "/Users/sam") == .folder("/"))
    }

    @Test("a file becomes one bubble")
    func file() {
        #expect(resolve("film.mov") == .file("/Users/sam/Downloads/film.mov"))
        #expect(resolve("./Downloads/../Downloads/film.mov", from: "/Users/sam") == .file("/Users/sam/Downloads/film.mov"))
    }

    @Test("anything else is told back as typed")
    func invalid() {
        #expect(resolve("nothing-here") == .invalid("nothing-here"))
        #expect(resolve("~other/x") == .invalid("~other/x"))
        #expect(resolve("") == .folder("/Users/sam/Downloads"))
    }

    @Test("the share of the disk reads at a glance")
    func percent() {
        #expect(ByteFormat.percent(0) == "0%")
        #expect(ByteFormat.percent(0.0004) == "<0.1%")
        #expect(ByteFormat.percent(0.024) == "2.4%")
        #expect(ByteFormat.percent(0.34) == "34%")
        #expect(ByteFormat.percent(3) == "100%")
    }
}

@Suite struct RealPathTests {
    @Test("a system link like /tmp gives the folder the scan can open")
    func systemLinks() {
        #expect(LaunchTarget.realPath("/tmp") == "/private/tmp")
        #expect(LaunchTarget.realPath("/var") == "/private/var")
        #expect(LaunchTarget.realPath("/nowhere/at/all") == "/nowhere/at/all")
    }
}
