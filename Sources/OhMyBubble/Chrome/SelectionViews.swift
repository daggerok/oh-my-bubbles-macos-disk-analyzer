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
            Button(tr("Review")) { state.showsReview.toggle() }
                .popover(isPresented: $state.showsReview, arrowEdge: .top) { ReviewList(state: state) }
                .help(tr("The selected items, biggest first"))
            Button(tr("Clear")) { state.clearSelection() }
            Button(tr("Remove..."), role: .destructive) { state.removeSelection() }
                .help(tr("Remove the selected items (Cmd-Delete). Asks twice"))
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
        let free = state.willFree.map { tr("will free about %@", ByteFormat.string($0)) } ?? tr("counting what it will free...")
        let items = count == 1 ? tr("1 item") : tr("%lld items", count)
        return tr("%@ selected · %@ on disk · %@", items, size, free)
    }
}

/// The selected items, biggest first. A click on a row shows the item in its folder, the checkbox drops it
private struct ReviewList: View {
    let state: AppState

    var body: some View {
        let picks = state.selection.roots
        VStack(alignment: .leading, spacing: 8) {
            Text(picks.count == 1 ? tr("1 selected item") : tr("%lld selected items", picks.count)).font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(picks, id: \.path) { pick in
                        let excluded = state.selection.exclusions(below: pick.path).count
                        HStack(spacing: 8) {
                            Button { state.deselect(pick.path) } label: { Image(systemName: "checkmark.square.fill") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.tint)
                                .help(tr("Take it out of the selection"))
                            Button { state.jump(to: pick.path) } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(pick.path.last ?? "").lineLimit(1).truncationMode(.middle)
                                        Text(state.shortPath(PathDisplay.join(state.rootPath, Array(pick.path.dropLast()))) + (excluded > 0 ? tr(" · %lld inside not selected", excluded) : ""))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(ByteFormat.string(pick.info.size)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(tr("Show it in its folder"))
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
