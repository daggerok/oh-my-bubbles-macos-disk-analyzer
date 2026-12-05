/// The bundle id of the app, and the one-time move from the id it had until 2026-12-04 (owner decision R23).
/// This file and its test are the only places that still name the old id
public enum AppIdentity {
    public static let bundleID = "io.github.daggerok.ohmybubbles"
    public static let oldBundleID = "io.github.daggerok.ohmybubble"
}

/// What the first launch under the new id has to do. Pure: what exists in, the steps out. Only the two folders
/// named after the old id and the old settings are ever touched; a second run finds nothing to do
public enum IdentityMigration {
    public enum Step: Equatable, Sendable {
        /// The new folder does not exist: the old one becomes it
        case move(from: String, to: String)
        /// Both exist (a move was cut short): what the new one lacks moves over, then the old folder goes
        case merge(from: String, to: String)
        /// Every old setting except `skipping` goes into the new settings
        case copySettings(skipping: [String])
        case removeOldSettings
    }

    /// Never carried over: Full Disk Access belongs to the bundle id, so the new id has to ask once more
    public static let skippedSettings = ["onboarding"]

    /// `library` is "/Users/me/Library"
    public static func plan(library: String, exists: (String) -> Bool, hasOldSettings: Bool, newSettingsEmpty: Bool) -> [Step] {
        var steps: [Step] = []
        for parent in ["Caches", "Application Support"] {
            let old = "\(library)/\(parent)/\(AppIdentity.oldBundleID)"
            let new = "\(library)/\(parent)/\(AppIdentity.bundleID)"
            guard exists(old) else { continue }
            steps.append(exists(new) ? .merge(from: old, to: new) : .move(from: old, to: new))
        }
        if hasOldSettings {
            if newSettingsEmpty { steps.append(.copySettings(skipping: skippedSettings)) }
            steps.append(.removeOldSettings)
        }
        return steps
    }
}
