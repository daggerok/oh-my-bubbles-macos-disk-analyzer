import Testing
@testable import BubbleCore

@Suite("Move to the new bundle id")
struct IdentityMigrationTests {
    private let library = "/Users/me/Library"
    private let oldCache = "/Users/me/Library/Caches/io.github.daggerok.ohmybubble"
    private let newCache = "/Users/me/Library/Caches/io.github.daggerok.ohmybubbles"
    private let oldSupport = "/Users/me/Library/Application Support/io.github.daggerok.ohmybubble"
    private let newSupport = "/Users/me/Library/Application Support/io.github.daggerok.ohmybubbles"

    private func plan(_ existing: Set<String>, old: Bool, newEmpty: Bool) -> [IdentityMigration.Step] {
        IdentityMigration.plan(library: library, exists: { existing.contains($0) }, hasOldSettings: old, newSettingsEmpty: newEmpty)
    }

    @Test("the first launch moves both folders and the settings")
    func first() {
        #expect(plan([oldCache, oldSupport], old: true, newEmpty: true) == [
            .move(from: oldCache, to: newCache), .move(from: oldSupport, to: newSupport),
            .copySettings(skipping: ["onboarding"]), .removeOldSettings,
        ])
    }

    @Test("a second run has nothing to do")
    func again() {
        #expect(plan([newCache, newSupport], old: false, newEmpty: false).isEmpty)
        #expect(plan([], old: false, newEmpty: true).isEmpty)
    }

    @Test("a move that was cut short is finished: the new folder wins, new settings are not overwritten")
    func halfDone() {
        #expect(plan([oldCache, newCache, newSupport], old: true, newEmpty: false) == [.merge(from: oldCache, to: newCache), .removeOldSettings])
    }

    @Test("only the two folders named after the old id are ever touched")
    func onlyOwnPaths() {
        var asked: [String] = []
        _ = IdentityMigration.plan(library: library, exists: { asked.append($0); return true }, hasOldSettings: false, newSettingsEmpty: true)
        #expect(Set(asked) == [oldCache, newCache, oldSupport, newSupport])
    }

    @Test("Full Disk Access is asked again under the new id")
    func asksAgain() {
        #expect(IdentityMigration.skippedSettings == ["onboarding"])
        #expect(AppIdentity.bundleID == AppIdentity.oldBundleID + "s")
    }
}
