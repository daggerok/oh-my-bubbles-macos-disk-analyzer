import Darwin
import Foundation

/// macOS has no question for Full Disk Access: the user flips a switch in System Settings. The app can only look
public enum FullDiskAccess {
    /// True when a file only Full Disk Access opens can be opened. The attempt also puts the app into the list
    /// of System Settings, so the user only has to turn its switch on
    public static var isGranted: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let probes = [home + "Library/Application Support/com.apple.TCC/TCC.db", "/Library/Application Support/com.apple.TCC/TCC.db"]
        for probe in probes {
            let descriptor = open(probe, O_RDONLY | O_CLOEXEC)
            if descriptor >= 0 {
                close(descriptor)
                return true
            }
        }
        return false
    }

    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")!
}
