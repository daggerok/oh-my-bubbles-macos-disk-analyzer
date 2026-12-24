import AppKit
import BubbleCore
import BubbleScan
import Foundation
import SwiftUI

/// Settings -> Removed items (owner request R28): what the app removed and where it is now, putting things back,
/// and the two ways to free the space for good. Both delete only inside a Trash folder and ask twice
extension AppState {
    /// Reads the removal log and measures the Trash, off the main thread
    func loadRemovedItems() {
        let remover = remover
        removedRun += 1
        let run = removedRun
        Task {
            let (items, bytes) = await Task.detached(priority: .utility) { (remover.log.removedItems(), remover.trashSize()) }.value
            guard run == removedRun else { return }
            removedItems = items
            trashBytes = bytes
        }
    }

    var removedInTrash: [RemovedItem] { removedItems.filter { $0.place == .inTrash } }

    /// Finder with the item selected: in the Trash while it is there, at its own place after it was put back or deleted only in part
    func reveal(_ item: RemovedItem) {
        let path = item.place == .inTrash ? item.record.trash : [.putBack, .partlyDeleted].contains(item.place) ? item.record.original : nil
        guard let path else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    func putBack(_ item: RemovedItem) {
        let remover = remover
        Task {
            let outcomes = await Task.detached { remover.putBack([item.record]) }.value
            let failure = outcomes.first?.error.map { tr("%@: %@", item.name, $0) }
            if remover.dryRun {
                removedNote = failure ?? tr("Dry run: \"%@\" would be put back, nothing was touched", item.name)
                return
            }
            removedNote = failure ?? outcomes.first?.logError ?? tr("Put back \"%@\"", item.name)
            canUndo = remover.canUndo
            rescanFolders(outcomes.filter { $0.error == nil }.compactMap { treePath(of: ProtectionPolicy.parent(of: $0.path)) })
            loadRemovedItems()
        }
    }

    /// After both questions: the items of the list that are in the Trash are deleted for good
    func purgeRemovedItems() {
        let remover = remover
        let records = removedInTrash.map(\.record)
        guard !records.isEmpty else { return }
        Task {
            let outcomes = await Task.detached { remover.purge(records) }.value
            let failed = outcomes.filter { $0.error != nil }
            let freed = outcomes.filter { $0.error == nil }.reduce(Int64(0)) { $0 + $1.size }
            removedNote = remover.dryRun ? tr("Dry run: nothing was deleted")
                : failed.isEmpty ? tr("Deleted from the Trash for good · %@", ByteFormat.string(freed))
                : trn("%lld items could not be deleted", failed.count)
            canUndo = remover.canUndo
            loadRemovedItems()
        }
    }

    /// After both questions: everything in the Trash is deleted for good, also what other apps put there
    func emptyWholeTrash() {
        let remover = remover
        Task {
            let failures = await Task.detached { remover.emptyTrash() }.value
            removedNote = remover.dryRun ? tr("Dry run: nothing was deleted")
                : failures.isEmpty ? tr("The Trash is empty") : trn("%lld items could not be deleted", failures.count)
            canUndo = remover.canUndo
            loadRemovedItems()
        }
    }

    /// `--demo removed --root <made-up folder> --trash-root <made-up Trash> --out <path>`: removes three items of the
    /// made-up folder, puts one back, deletes one from the made-up Trash, and draws the tab into `<path>.png` without
    /// a window. Refuses to run without both made-up folders
    func drawRemovedPicture() {
        guard let output = options.output, options.trashRoot != nil, options.root != nil else {
            NSApp.terminate(nil)
            return
        }
        let items = level.items.filter(\.isReal).prefix(3).map { item -> RemovalItem in
            let path = PathDisplay.join(rootPath, [item.name])
            var status = stat()
            lstat(path, &status)
            return RemovalItem(path: path, fileID: UInt64(status.st_ino), size: item.size, flags: item.flags)
        }
        _ = remover.remove(Array(items), mode: .trash)
        let listed = remover.log.removedItems()
        if listed.count > 2 {
            _ = remover.putBack([listed[1].record])
            _ = remover.purge([listed[2].record])
        }
        removedItems = remover.log.removedItems()
        trashBytes = remover.trashSize()
        removedNote = tr("Put back \"%@\"", removedItems.first { $0.place == .putBack }?.name ?? "")
        let picture = VStack(alignment: .leading, spacing: 0) {
            RemovedItemsList(state: self)
            Divider()
            TrashFooter(state: self, question: .constant(nil))
        }
        .frame(width: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, canvas.isDark ? .dark : .light)
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
            try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: output + ".png"))
        }
        print(removedItems.map { $0.name + ": " + RemovedItemRow.title(of: $0.place) }.joined(separator: "; "))
        NSApp.terminate(nil)
    }
}
