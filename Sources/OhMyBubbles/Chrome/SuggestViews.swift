import BubbleCore
import SwiftUI

/// What the app thinks can go, in plain words, grouped by how sure it is. A check box puts the row into the
/// normal selection: nothing is removed from here
struct SuggestionsPanel: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(tr("Suggestions")).font(.headline)
                    Spacer()
                    Button { state.toggleSuggestions() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(tr("Close"))
                }
                Text(state.suggestions.isEmpty
                    ? tr("Nothing to suggest in this picture")
                    : tr("About %@ could be freed. Check what you want to go, then use Remove below: the app asks twice", ByteFormat.string(state.suggestedBytes)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(SuggestionTier.allCases, id: \.self) { tier in
                        let rows = state.suggestions.filter { $0.suggestion.tier == tier }
                        if !rows.isEmpty { group(tier, rows) }
                    }
                }
                .padding(12)
            }
        }
        .frame(width: 400)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
        .accessibilityLabel(tr("Suggestions"))
    }

    private func group(_ tier: SuggestionTier, _ rows: [SuggestionRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(tier.title).font(.subheadline.bold())
                Spacer()
                Text(ByteFormat.string(rows.reduce(0) { $0 + $1.suggestion.size })).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(tier.subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(rows) { row in SuggestionRowView(state: state, row: row) }
        }
    }
}

struct SuggestionRowView: View {
    let state: AppState
    let row: SuggestionRow

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if row.blocked == nil {
                Toggle("", isOn: Binding(get: { state.isChecked(row) }, set: { state.check(row, $0) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .accessibilityLabel(row.text.title)
            } else {
                Image(systemName: "info.circle").foregroundStyle(.secondary).frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(ByteFormat.string(row.suggestion.size)).font(.callout).monospacedDigit()
                }
                Text(row.text.reason + ". " + row.text.cost).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                // the second line: what a technical person calls it, and where it is
                Text(row.text.technical + " · " + state.shortPath(row.shownPath))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(row.shownPath)
                HStack(spacing: 10) {
                    Button(tr("Show on the picture")) { state.reveal(row) }
                    if row.suggestion.kind == .usual { Button(tr("Stop suggesting this name")) { state.forget(row) } }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var title: String {
        if row.suggestion.kind == .usual, let name = row.suggestion.path.last {
            return tr("\"%@\" - removed %lld times before", name, row.suggestion.times)
        }
        return row.text.title
    }
}
