import BubbleCore
import Foundation

/// Carries out `IdentityMigration.plan`: the app's own cache, removal log and settings move to the new bundle id
public enum IdentityMigrator {
    /// Called once at launch of the real app, before any setting is read
    public static func run() {
        let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library").path(percentEncoded: false)
        let defaults = UserDefaults.standard
        let old = defaults.persistentDomain(forName: AppIdentity.oldBundleID) ?? [:]
        let new = defaults.persistentDomain(forName: AppIdentity.bundleID) ?? [:]
        let steps = IdentityMigration.plan(
            library: library.hasSuffix("/") ? String(library.dropLast()) : library,
            exists: { FileManager.default.fileExists(atPath: $0) }, hasOldSettings: !old.isEmpty, newSettingsEmpty: new.isEmpty)
        for step in steps {
            switch step {
            case .move, .merge: apply(step)
            case .copySettings(let skipping):
                for (key, value) in old where !skipping.contains(key) { defaults.set(value, forKey: key) }
            case .removeOldSettings:
                defaults.removePersistentDomain(forName: AppIdentity.oldBundleID)
            }
        }
    }

    /// The folder steps; settings steps are not for here
    public static func apply(_ step: IdentityMigration.Step) {
        let files = FileManager.default
        switch step {
        case .move(let from, let to):
            try? files.moveItem(atPath: from, toPath: to)
        case .merge(let from, let to):
            for name in (try? files.contentsOfDirectory(atPath: from)) ?? [] where !files.fileExists(atPath: to + "/" + name) {
                try? files.moveItem(atPath: from + "/" + name, toPath: to + "/" + name)
            }
            // what is left has a newer twin in the new folder
            try? files.removeItem(atPath: from)
        case .copySettings, .removeOldSettings: break
        }
    }
}
