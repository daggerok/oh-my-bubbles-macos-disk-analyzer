/// Why a place is never removed. The plain line is what a person reads on the card and in the menu, the technical
/// one is its second line. Tier "Never" of the suggestions: none of these is ever offered
public enum ProtectedKind: String, Sendable, CaseIterable {
    case notAPath, disk, notSingle, mountPoint, restricted, dataless, locked, readOnly
    case system, swap, systemStore, standardFolder, home, trash, appItself
    case mail, messages, keychains, preferences, appData, iCloudDrive, cloudStorage, calendarsContacts, safari, photosData, photosLibrary, sshKeys

    /// For a person who does not know how macOS is built
    public var plain: String {
        switch self {
        case .notAPath: tr("This is not a place on the disk the app can name exactly")
        case .disk: tr("This is the disk itself")
        case .notSingle: tr("This bubble stands for many things at once: open it and pick what to remove")
        case .mountPoint: tr("Another disk is connected here")
        case .restricted: tr("macOS guards this and lets no app remove it")
        case .dataless: tr("This lives in iCloud, not on this Mac: removing it here would remove it from iCloud too")
        case .locked: tr("The app has not looked inside yet: give Full Disk Access first")
        case .readOnly: tr("Nothing can be changed on this disk")
        case .system: tr("macOS needs this to start")
        case .swap: tr("macOS uses this as extra memory and to wake from sleep")
        case .systemStore: tr("The disk keeps its own records here")
        case .standardFolder: tr("Apps and macOS expect this folder to exist: remove what is inside it instead")
        case .home: tr("This is your home folder: remove what is inside it instead")
        case .trash: tr("This is already in the Trash: empty the Trash in Finder")
        case .appItself: tr("This is Oh my Bubbles itself")
        case .mail: tr("Mail keeps your messages here")
        case .messages: tr("Messages keeps your conversations and their photos here")
        case .keychains: tr("Your saved passwords live here")
        case .preferences: tr("Apps keep your settings here")
        case .appData: tr("Apps keep your data here: remove a single app's folder inside it, not the whole place")
        case .iCloudDrive: tr("This is iCloud Drive: removing here removes it from iCloud and your other devices")
        case .cloudStorage: tr("This is a cloud drive: removing here removes it from the cloud and your other devices")
        case .calendarsContacts: tr("Your calendars and contacts live here")
        case .safari: tr("Safari keeps your bookmarks and history here")
        case .photosData: tr("Photos keeps what it knows about your pictures here")
        case .photosLibrary: tr("This is inside a Photos library: remove pictures in Photos itself")
        case .sshKeys: tr("The keys you sign in to servers with live here")
        }
    }

    /// What a technical person calls it
    public var technical: String {
        switch self {
        case .notAPath: tr("Not a full plain path")
        case .disk: tr("Volume root")
        case .notSingle: tr("Not a single file or folder")
        case .mountPoint: tr("Mount point")
        case .restricted: tr("System Integrity Protection")
        case .dataless: tr("Dataless iCloud file")
        case .locked: tr("Not scanned (limited mode)")
        case .readOnly: tr("Read-only volume")
        case .system: tr("Part of macOS")
        case .swap: "/private/var/vm"
        case .systemStore: tr("System store of the volume")
        case .standardFolder: tr("Standard folder")
        case .home: tr("Home folder")
        case .trash: "~/.Trash"
        case .appItself: tr("The running app bundle")
        case .mail: "~/Library/Mail"
        case .messages: "~/Library/Messages"
        case .keychains: "~/Library/Keychains"
        case .preferences: "~/Library/Preferences"
        case .appData: "~/Library/Application Support, Containers, Group Containers"
        case .iCloudDrive: "~/Library/Mobile Documents"
        case .cloudStorage: "~/Library/CloudStorage"
        case .calendarsContacts: "~/Library/Calendars, AddressBook"
        case .safari: "~/Library/Safari"
        case .photosData: "~/Library/Photos"
        case .photosLibrary: tr("Part of a .photoslibrary package")
        case .sshKeys: "~/.ssh"
        }
    }
}
