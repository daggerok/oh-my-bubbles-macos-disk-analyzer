import BubbleCore
import SwiftUI

/// The line that appears with a selection: how much is selected, what it will free, and what to do with it
struct SelectionTray: View {
    @Bindable var state: AppState

    var body: some View {
        let picks = state.selection.roots
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            Text(summary(picks.count)).lineLimit(1)
            Spacer()
            Button("Review") { state.showsReview.toggle() }
                .popover(isPresented: $state.showsReview, arrowEdge: .top) { ReviewList(state: state) }
                .help("The selected items, biggest first")
            Button("Clear") { state.clearSelection() }
            Button("Remove...", role: .destructive) { state.removeSelection() }
                .help("Remove the selected items (Cmd-Delete). Asks twice")
        }
        .controlSize(.small)
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(.tint.opacity(0.12))
    }

    private func summary(_ count: Int) -> String {
        let size = ByteFormat.string(state.selection.total)
        let free = state.willFree.map { "will free about \(ByteFormat.string($0))" } ?? "counting what it will free..."
        return "\(count == 1 ? "1 item" : "\(count) items") selected · \(size) on disk · \(free)"
    }
}

/// The selected items, biggest first. A click on a row shows the item in its folder, the checkbox drops it
private struct ReviewList: View {
    let state: AppState

    var body: some View {
        let picks = state.selection.roots
        VStack(alignment: .leading, spacing: 8) {
            Text(picks.count == 1 ? "1 selected item" : "\(picks.count) selected items").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(picks, id: \.path) { pick in
                        let excluded = state.selection.exclusions(below: pick.path).count
                        HStack(spacing: 8) {
                            Button { state.deselect(pick.path) } label: { Image(systemName: "checkmark.square.fill") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.tint)
                                .help("Take it out of the selection")
                            Button { state.jump(to: pick.path) } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(pick.path.last ?? "").lineLimit(1).truncationMode(.middle)
                                        Text(state.shortPath(PathDisplay.join(state.rootPath, Array(pick.path.dropLast()))) + (excluded > 0 ? " · \(excluded) inside not selected" : ""))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(ByteFormat.string(pick.info.size)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Show it in its folder")
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .frame(width: 480)
            .frame(maxHeight: 320)
        }
        .padding(14)
    }
}
