/// Without Full Disk Access macOS asks one question per protected folder. Limited mode never opens these, so no
/// chain of system prompts appears; they show as locked bubbles
public enum LimitedMode {
    public static func skippedFolders(home: String) -> Set<String> {
        let inHome = [
            "Desktop", "Documents", "Downloads", "Pictures",
            "Library/Mobile Documents", "Library/CloudStorage", "Library/Containers", "Library/Group Containers",
            "Library/Mail", "Library/Messages", "Library/Safari", "Library/Calendars", "Library/Reminders",
            "Library/Application Support/AddressBook", "Library/Application Support/CloudDocs",
            "Library/Application Support/com.apple.TCC", "Library/Application Support/FileProvider",
            "Library/Daemon Containers", "Library/Biome", "Library/Metadata", "Library/Suggestions",
            "Library/Photos", "Library/HomeKit", "Library/IdentityServices", "Library/Cookies",
            "Library/Autosave Information", "Library/Shortcuts", "Library/Sharing", "Library/Trial",
            "Library/StatusKit", "Library/PersonalizationPortrait", "Library/DoNotDisturb", "Library/Assistant",
            "Library/Caches/com.apple.Safari", "Library/Caches/CloudKit", "Library/Caches/com.apple.HomeKit",
            "Library/com.apple.aiml.instrumentation", "Library/IntelligencePlatform", "Library/DuetExpertCenter",
            "Library/ContainerManager", "Library/Stocks", "Library/News", "Library/Weather", ".Trash",
        ]
        return Set(inHome.map { home + "/" + $0 })
    }
}
