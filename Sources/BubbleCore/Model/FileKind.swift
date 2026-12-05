/// The 8 groups files are colored by
public enum FileKind: UInt8, Sendable, CaseIterable {
    case video, image, audio, archive, app, code, document, other

    private static let table: [String: FileKind] = {
        var table: [String: FileKind] = [:]
        func add(_ kind: FileKind, _ list: String) { for item in list.split(separator: " ") { table[String(item)] = kind } }
        add(.video, "mp4 mov mkv avi m4v webm wmv flv mpg mpeg ts m2ts")
        add(.image, "jpg jpeg png gif heic heif tiff tif bmp raw cr2 nef arw dng webp svg psd icns ico photoslibrary")
        add(.audio, "mp3 m4a wav flac aac aiff aif ogg opus caf band logicx")
        add(.archive, "zip tar gz tgz bz2 xz 7z rar dmg iso pkg sparseimage sparsebundle xip zst jar war raw qcow2 vmdk vdi img")
        add(.app, "app framework dylib so bundle kext plugin appex xpc dsym a o")
        add(.code, "swift js ts tsx jsx py rb go rs java kt scala c h cpp hpp m mm sh json yaml yml xml html css sql db sqlite sqlite3 pack idx bin dat log lock map wasm class")
        add(.document, "pdf doc docx xls xlsx ppt pptx pages numbers key txt md rtf epub csv")
        return table
    }()

    private static let packages: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "appex", "xpc", "photoslibrary", "musiclibrary", "tvlibrary",
        "imovielibrary", "fcpbundle", "band", "logicx", "sparsebundle", "xcodeproj", "xcworkspace", "playground",
        "xcarchive", "dsym", "docset", "rtfd", "component", "mdimporter", "qlgenerator", "saver", "prefpane", "vst",
        "vst3", "lpdf", "photolibrary", "aplibrary", "migratedphotolibrary", "pvm", "vmwarevm", "utm",
    ]

    /// A folder with one of these extensions is shown by Finder as a single item
    public static func isPackage(name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return packages.contains(name[name.index(after: dot)...].lowercased())
    }

    public init(name: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            self = .other
            return
        }
        self = Self.table[name[name.index(after: dot)...].lowercased()] ?? .other
    }
}
