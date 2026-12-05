import BubbleCore
import SwiftUI

/// "Duplicates: 14 GB in 230 groups" in the toolbar
struct DuplicateChip: View {
    let state: AppState

    var body: some View {
        let summary = state.duplicateSummary
        Button { state.toggleDuplicates() } label: {
            Label(trn("Duplicates: %@ in %lld groups", summary.groups, [ByteFormat.string(summary.bytes), summary.groups]), systemImage: "square.on.square")
                .labelStyle(.titleAndIcon)
                .font(.callout)
        }
        .help(tr("Files with the same content. Click to see them and pick what stays"))
    }
}

/// Groups of files with the same content, biggest win first. "Select the others" feeds the normal selection
struct DuplicatesPanel: View {
    @Bindable var state: AppState

    var body: some View {
        let summary = state.duplicateSummary
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(tr("Duplicates")).font(.headline)
                    Spacer()
                    Button { state.toggleDuplicates() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(tr("Close"))
                }
                Text(headline(summary)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Picker(tr("Which copy stays"), selection: $state.keepRule) {
                    ForEach(KeepRule.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .controlSize(.small)
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(state.duplicates.prefix(300)) { group in DuplicateGroupView(state: state, group: group) }
                }
                .padding(12)
            }
        }
        .frame(width: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
        .accessibilityLabel(tr("Duplicates"))
    }

    private func headline(_ summary: (bytes: Int64, groups: Int)) -> String {
        if let progress = state.duplicateProgress { return tr("Looking for duplicates: %lld of %lld files", progress.done, progress.total) }
        if !state.looksForDuplicates { return tr("The search is off: Settings -> Scanning -> Look for duplicates") }
        if state.duplicates.isEmpty { return tr("No files with the same content of 1 MB or more in this picture") }
        return tr("Keeping one copy of each would free about %@. Pick what stays, select the others, then use Remove below: the app asks twice", ByteFormat.string(summary.bytes))
    }
}

struct DuplicateGroupView: View {
    let state: AppState
    let group: DuplicateGroup

    var body: some View {
        let kept = state.keeper(of: group)
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).fixedSize(horizontal: false, vertical: true)
            ForEach(group.files, id: \.path) { file in
                HStack(spacing: 6) {
                    Button { state.keep(file, in: group) } label: {
                        Image(systemName: file.path == kept?.path ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(file.path == kept?.path ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(group.alreadyShared)
                    .help(tr("Keep this copy"))
                    .accessibilityLabel(tr("Keep this copy"))
                    Text(state.shownPath(file)).font(.caption).lineLimit(1).truncationMode(.middle).help(state.shownPath(file))
                    Spacer(minLength: 4)
                    Text(Date(timeIntervalSince1970: TimeInterval(file.mtime)).formatted(date: .numeric, time: .omitted))
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    Button { state.reveal(file) } label: { Image(systemName: "scope") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(tr("Show on the picture"))
                }
            }
            if !group.alreadyShared {
                HStack(spacing: 10) {
                    Button(tr("Select the others")) { state.selectOthers(of: group) }
                    Button(tr("Merge into clones")) { state.mergeIntoClones(group) }
                        .help(tr("Keeps every copy where it is and lets them share one piece of the disk"))
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var title: String {
        let name = group.files.first?.name ?? ""
        if group.alreadyShared {
            return trn("%lld copies of \"%@\" already share their space: removing them frees nothing", group.files.count, [group.files.count, name])
        }
        return trn("%lld copies of \"%@\" - keep one and free %@", group.files.count, [group.files.count, name, ByteFormat.string(group.reclaimable)])
    }
}
