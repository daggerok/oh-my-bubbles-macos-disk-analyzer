/// How sure a suggestion is, in the order the panel shows them. "Never" is not a tier of the list: those places
/// are not offered at all (see `ProtectedKind`)
public enum SuggestionTier: Int, Sendable, CaseIterable, Comparable {
    /// Comes back by itself
    case safe = 1
    /// Comes back at a cost the row names
    case ifNeeded = 2
    /// What the user removed before; never preselected
    case usual = 3
    /// The user's own files; never preselected
    case checkFirst = 4

    public static func < (left: SuggestionTier, right: SuggestionTier) -> Bool { left.rawValue < right.rawValue }

    public var title: String {
        switch self {
        case .safe: tr("Safe to remove")
        case .ifNeeded: tr("Remove if you really need the space")
        case .usual: tr("You usually remove these")
        case .checkFirst: tr("Check first")
        }
    }

    public var subtitle: String {
        switch self {
        case .safe: tr("Apps and tools make these again by themselves when they need them")
        case .ifNeeded: tr("Nothing breaks, but each row says what it will cost you later")
        case .usual: tr("You removed things like these before")
        case .checkFirst: tr("These are your own files: look before you remove")
        }
    }
}

/// Every kind of thing the app can suggest to remove
public enum SuggestionKind: String, Sendable, CaseIterable {
    case nodeModules, mavenTarget, swiftBuild, dist, parcelCache, projectDerivedData
    case xcodeDerivedData, appCache, homebrewCache, mavenCopies, codeSignClone, trash
    case deviceSupport, simulators, mavenRepository, gradle, oldIDE, dockerDisk, podman, aiModels
    case usual
    case oldDownloads
}

/// The words of one kind: plain ones first, the technical name as the second line
public struct SuggestionText: Sendable, Equatable {
    public var tier: SuggestionTier
    /// What it is, for a person who does not know what a cache is
    public var title: String
    /// Why it can go
    public var reason: String
    /// What removing it costs and how it comes back
    public var cost: String
    /// What a developer calls it
    public var technical: String
}

public enum SuggestionCatalog {
    public static func text(for kind: SuggestionKind) -> SuggestionText {
        switch kind {
        case .nodeModules:
            SuggestionText(
                tier: .safe, title: tr("Downloaded parts of a web project you have not touched for a month"),
                reason: tr("Copies of public code the project downloaded. The project keeps the list of what it needs"),
                cost: tr("Comes back with one install command the next time you work on the project"), technical: "node_modules")
        case .mavenTarget:
            SuggestionText(
                tier: .safe, title: tr("Build results of a project you have not touched for a month"),
                reason: tr("Made from the source code of the project, which stays"),
                cost: tr("The next build of this project makes them again and takes a little longer"), technical: "target")
        case .swiftBuild:
            SuggestionText(
                tier: .safe, title: tr("Build results of a Swift project you have not touched for a month"),
                reason: tr("Made from the source code of the project, which stays"),
                cost: tr("The next build of this project makes them again and takes a little longer"), technical: ".build")
        case .dist:
            SuggestionText(
                tier: .safe, title: tr("The packed version of a web project you have not touched for a month"),
                reason: tr("Made from the source code of the project, which stays"),
                cost: tr("The next build of this project makes it again"), technical: "dist")
        case .parcelCache:
            SuggestionText(
                tier: .safe, title: tr("Speed-up files of a web project you have not touched for a month"),
                reason: tr("Kept only to make the next build faster"),
                cost: tr("The next build of this project is slower once"), technical: ".parcel-cache")
        case .projectDerivedData:
            SuggestionText(
                tier: .safe, title: tr("Build results of an Xcode project you have not touched for a month"),
                reason: tr("Made from the source code of the project, which stays"),
                cost: tr("The next build of this project makes them again"), technical: "DerivedData")
        case .xcodeDerivedData:
            SuggestionText(
                tier: .safe, title: tr("Build results Xcode keeps for all your projects"),
                reason: tr("Made from source code, which stays where it is"),
                cost: tr("Xcode builds each project from scratch once, that takes longer"), technical: "Xcode DerivedData")
        case .appCache:
            SuggestionText(
                tier: .safe, title: tr("Temporary files of an app that is not running now"),
                reason: tr("Apps keep downloaded and prepared things here to open faster. The app's documents and settings are somewhere else"),
                cost: tr("The app makes them again; its first start may be slower"), technical: tr("App cache"))
        case .homebrewCache:
            SuggestionText(
                tier: .safe, title: tr("Installers of tools you already installed"),
                reason: tr("Homebrew keeps what it downloaded. The installed tools stay"),
                cost: tr("Downloads again only if you reinstall a tool"), technical: tr("Homebrew cache"))
        case .mavenCopies:
            SuggestionText(
                tier: .safe, title: tr("Extra copies of downloaded Java libraries"),
                reason: tr("Copies of the main library folder made by tools for one task"),
                cost: tr("Nothing: the main folder stays"), technical: "~/.m2/repository-*")
        case .codeSignClone:
            SuggestionText(
                tier: .safe, title: tr("Leftover copies a browser made of itself"),
                reason: tr("The browser copies itself at start and should clean up. These stayed behind and the browser is not running"),
                cost: tr("Nothing: the browser makes a fresh one at its next start"), technical: "code_sign_clone")
        case .trash:
            SuggestionText(
                tier: .safe, title: tr("The Trash is not empty"),
                reason: tr("What lies in the Trash still takes space"),
                cost: tr("Empty it in Finder when you are sure: after that nothing can be put back"), technical: tr("Trash"))
        case .deviceSupport:
            SuggestionText(
                tier: .ifNeeded, title: tr("Files Xcode keeps for iPhones and iPads you connected"),
                reason: tr("One set for every iOS version it has seen; old versions are rarely needed again"),
                cost: tr("Xcode makes the set again when you connect a device with that iOS version, that takes a few minutes"),
                technical: "iOS DeviceSupport")
        case .simulators:
            SuggestionText(
                tier: .ifNeeded, title: tr("Pretend iPhones and iPads of Xcode with their apps and data"),
                reason: tr("Used only to test apps on this Mac"),
                cost: tr("Apps and data inside the simulators are lost; Xcode makes empty simulators again"),
                technical: "CoreSimulator Devices")
        case .mavenRepository:
            SuggestionText(
                tier: .ifNeeded, title: tr("Java libraries downloaded for your projects"),
                reason: tr("Public libraries that can be downloaded again"),
                cost: tr("The next build of every Java project downloads its libraries again: slow, and it needs the network"),
                technical: "~/.m2/repository")
        case .gradle:
            SuggestionText(
                tier: .ifNeeded, title: tr("Libraries and speed-up files of the Gradle build tool"),
                reason: tr("Public libraries and build results that can be made again"),
                cost: tr("The next build of every Gradle project downloads and builds everything again: slow, and it needs the network"),
                technical: "~/.gradle")
        case .oldIDE:
            SuggestionText(
                tier: .ifNeeded, title: tr("Files of an older version of a coding app"),
                reason: tr("A newer version of the same app is installed and has its own files"),
                cost: tr("Settings of the old version are lost. Fine when you no longer open that version"),
                technical: tr("JetBrains folder of an older version"))
        case .dockerDisk:
            SuggestionText(
                tier: .ifNeeded, title: tr("Everything Docker holds, in one big file"),
                reason: tr("Docker is not running and this file was not used for a month"),
                cost: tr("All Docker images, containers and their data are lost. Images download again, data inside containers does not"),
                technical: "Docker.raw")
        case .podman:
            SuggestionText(
                tier: .ifNeeded, title: tr("Everything Podman holds"),
                reason: tr("Images and containers that can be downloaded and made again"),
                cost: tr("All Podman images, containers and their data are lost. Images download again, data inside containers does not"),
                technical: "~/.local/share/containers")
        case .aiModels:
            SuggestionText(
                tier: .ifNeeded, title: tr("Downloaded AI models"),
                reason: tr("Big files that the AI apps downloaded and can download again"),
                cost: tr("Each model downloads again the next time you use it: many gigabytes, and it needs the network"),
                technical: tr("AI model cache"))
        case .usual:
            SuggestionText(
                tier: .usual, title: tr("Has the same name as things you removed before"),
                reason: tr("You removed things with this name at least twice"),
                cost: tr("Look at it first: the app only knows the name, not what is inside"), technical: tr("Learned from your removals"))
        case .oldDownloads:
            SuggestionText(
                tier: .checkFirst, title: tr("An installer or archive in Downloads, older than a month"),
                reason: tr("Usually opened once and never needed again"),
                cost: tr("If you did not keep what was inside, it is gone: check that you no longer need it"),
                technical: tr("Installer or archive"))
        }
    }
}
