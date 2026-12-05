import BubbleCore
import SwiftUI

/// The folder on screen as a sortable list, floating over the bubbles (it never changes their size). Also the way
/// through the app for VoiceOver: every bubble is a row with a name and a size
struct ListPanel: View {
    @Bindable var state: AppState
    @State private var order = [KeyPathComparator(\LevelItem.size, order: .reverse)]
    @State private var picked: UInt64?

    private var rows: [LevelItem] { state.level.items.sorted(using: order) }

    var body: some View {
        Table(rows, selection: $picked, sortOrder: $order) {
            TableColumn(tr("Name"), value: \.name) { item in
                Text(item.flags.contains(.aggregate) ? trn("%@ smaller items", Int(item.items), shown: Int(item.items).formatted()) : item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.name)
            }
            TableColumn(tr("Size"), value: \.size) { item in
                Text(ByteFormat.string(item.size)).monospacedDigit()
            }
            .width(78)
            TableColumn(tr("Files"), value: \.items) { item in
                Text(Int(item.items).formatted(.number.notation(.compactName))).monospacedDigit()
            }
            .width(52)
        }
        .contextMenu(forSelectionType: UInt64.self) { _ in
        } primaryAction: { ids in
            guard let id = ids.first else { return }
            state.setFocus(id)
            state.openFocused()
        }
        .onChange(of: picked) { state.focusFromList(picked) }
        .onChange(of: state.focus) { if picked != state.focus { picked = state.focus } }
        .scrollContentBackground(.hidden)
        .accessibilityLabel(tr("Items of this folder"))
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }
}

/// Find by name below the folder on screen
struct SearchPanel: View {
    @Bindable var state: AppState
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Find by name in this folder"), text: $state.searchText)
                    .textFieldStyle(.plain)
                    .focused($typing)
                    .onSubmit { if let first = state.searchHits.first { state.reveal(first) } }
                if state.searching { ProgressView().controlSize(.small) }
                Button { state.toggleSearch() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(tr("Close (Esc)"))
            }
            .padding(10)
            if !state.searchHits.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(state.searchHits) { hit in
                            Button { state.reveal(hit) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: hit.isDirectory ? "folder" : "doc").foregroundStyle(.secondary).frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(hit.name).lineLimit(1).truncationMode(.middle)
                                        Text(hit.path.dropLast().joined(separator: " › "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                    }
                                    Spacer()
                                    Text(ByteFormat.string(hit.size)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            } else if state.searchText.trimmingCharacters(in: .whitespaces).count >= 2, !state.searching {
                Divider()
                Text(tr("Nothing found. Files under 1 MB are not searched by name"))
                    .font(.callout).foregroundStyle(.secondary).padding(10)
            }
        }
        .frame(width: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
        .onAppear { typing = true }
        .onExitCommand { state.toggleSearch() }
    }
}
