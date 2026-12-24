import BubbleCore
import BubbleScan
import SwiftUI

/// Settings -> Removed items: the list from the removal log and the Trash at the bottom
struct RemovedItemsPane: View {
    let state: AppState
    @State private var question: TwoQuestions.Question?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.removedItems.isEmpty {
                Text(tr("Nothing was removed with this app yet"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { RemovedItemsList(state: state) }
            }
            Divider()
            TrashFooter(state: state, question: $question)
        }
        .onAppear { state.loadRemovedItems() }
        .twoQuestions($question)
    }
}

/// The rows alone, so a picture of them can be drawn without a window
struct RemovedItemsList: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.removedItems) { item in
                RemovedItemRow(state: state, item: item)
                Divider()
            }
        }
    }
}

struct RemovedItemRow: View {
    let state: AppState
    let item: RemovedItem

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(state.shortPath(item.record.original)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(item.record.original)
                HStack(spacing: 6) {
                    Text(ByteFormat.string(item.record.size))
                    Text(item.record.date.formatted(date: .abbreviated, time: .shortened))
                    Text(RemovedItemRow.title(of: item.place)).foregroundStyle(RemovedItemRow.color(of: item.place))
                }
                .font(.caption)
                .monospacedDigit()
            }
            Spacer(minLength: 8)
            if item.place == .inTrash {
                Button(tr("Put back")) { state.putBack(item) }
            }
            if [.inTrash, .putBack, .partlyDeleted].contains(item.place) {
                Button(tr("Show in Finder")) { state.reveal(item) }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    static func title(of place: RemovedItem.Place) -> String {
        switch place {
        case .inTrash: tr("in the Trash")
        case .putBack: tr("put back")
        case .deleted: tr("deleted for good")
        case .partlyDeleted: tr("partly deleted, the rest is at its place")
        case .gone: tr("gone from the Trash")
        }
    }

    static func color(of place: RemovedItem.Place) -> Color {
        switch place {
        case .inTrash, .partlyDeleted: .orange
        case .putBack: .green
        case .deleted, .gone: .secondary
        }
    }
}

struct TrashFooter: View {
    let state: AppState
    @Binding var question: TwoQuestions.Question?

    var body: some View {
        let mine = state.removedInTrash
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("The Trash holds %@", state.trashBytes.map(ByteFormat.string) ?? "..."))
                Spacer()
                if let note = state.removedNote { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            HStack {
                Button(tr("Delete these from the Trash for good...")) {
                    let size = ByteFormat.string(mine.reduce(Int64(0)) { $0 + $1.record.size })
                    question = TwoQuestions.Question(
                        title: trn("Do you want to delete %lld items from the Trash for good?", mine.count),
                        detail: tr("Only what this app moved to the Trash: %@. It cannot be put back after that", size),
                        yes: tr("Yes, I want to delete")) { state.purgeRemovedItems() }
                }
                .disabled(mine.isEmpty)
                Button(tr("Empty the whole Trash...")) {
                    question = TwoQuestions.Question(
                        title: tr("Do you want to empty the whole Trash?"),
                        detail: tr("Everything in the Trash is deleted for good, also what other apps and you put there: %@. It cannot be put back after that", state.trashBytes.map(ByteFormat.string) ?? "..."),
                        yes: tr("Yes, I want to empty it")) { state.emptyWholeTrash() }
                }
                .disabled((state.trashBytes ?? 0) == 0)
            }
            Text(tr("Both ask twice. The first deletes only the items of this list that are in the Trash, the second everything the Trash holds"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
    }
}
