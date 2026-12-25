import BubbleCore
import BubbleScan
import SwiftUI

/// The two confirmations of every removal. In both, Cancel is the default (Return and Esc) and the removing
/// button has no shortcut
struct RemovalSheet: View {
    @Bindable var state: AppState
    let request: RemovalRequest
    @State private var armed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
            if request.step == 1 { first } else { second }
            if !request.going.isEmpty { cloudNote }
            HStack {
                if state.options.dryRun {
                    Label(tr("Dry run: nothing will be touched"), systemImage: "eye").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Cancel")) { state.cancelRemoval() }
                    .keyboardShortcut(.defaultAction)
                Button(request.step == 1 ? tr("Yes, I want to remove") : tr("Yes, I'm sure"), role: .destructive) {
                    if request.step == 1 { state.confirmFirst() } else { state.confirmSecond() }
                }
                .disabled(request.going.isEmpty || (request.step == 2 && (!armed || state.removalMeasure == nil)))
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 520)
        .onExitCommand { state.cancelRemoval() }
        .interactiveDismissDisabled()
        .task(id: request.step) {
            // a double click on dialog 1 must not pass through dialog 2
            armed = false
            try? await Task.sleep(for: .seconds(0.8))
            armed = true
        }
    }

    /// A folder may hold files that are only in iCloud. The last button waits until the folder is walked, so this is
    /// always said before anything goes
    @ViewBuilder private var cloudNote: some View {
        if let measure = state.removalMeasure {
            if measure.inCloud > 0 {
                Label(trn("%lld things inside are only in iCloud, not on this Mac: they will be removed from iCloud too", measure.inCloud), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if request.step == 2 {
            Text(tr("Looking for files that are only in iCloud...")).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var title: String {
        if request.step == 2 { return tr("Are you sure?") }
        if request.items.isEmpty { return tr("Nothing here can be removed") }
        return request.items.count == 1 ? tr("Do you want to remove \"%@\"?", name(request.items[0].path)) : trn("Do you want to remove %lld items?", request.items.count)
    }

    private var first: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !request.items.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(request.items.prefix(5), id: \.path) { item in
                        HStack {
                            Text(state.shortPath(item.path)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(ByteFormat.string(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if request.items.count > 5 { Text(tr("and %lld more", request.items.count - 5)).foregroundStyle(.secondary) }
                }
                Text(state.permanent ? tr("%@. This cannot be undone", amounts) : tr("%@ after you empty the Trash", amounts))
                    .fixedSize(horizontal: false, vertical: true)
                if let measure = state.removalMeasure, measure.kept > 0 {
                    Label(tr("%@ is shared with copies you keep and stays on disk", ByteFormat.string(measure.kept)), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(request.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !request.blocked.isEmpty {
                Text(trn("%lld items are protected and stay", request.blocked.count))
                    .foregroundStyle(.secondary)
                reasons(request.blocked.prefix(4).map { ($0.path, $0.reason) })
            }
            if !request.items.isEmpty {
                Toggle(tr("Delete permanently instead of moving to the Trash"), isOn: $state.permanent)
            }
        }
    }

    private var second: some View {
        VStack(alignment: .leading, spacing: 10) {
            let going = request.going
            let what = going.count == 1 ? "\"\(name(going[0].path))\"" : trn("%lld items", going.count)
            if going.isEmpty {
                Text(tr("Nothing will be removed"))
            } else if state.permanent {
Text(tr("%@, %@ will be deleted permanently. This cannot be undone", what, ByteFormat.string(size)))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
Text(tr("%@, %@ will be moved to the Trash", what, ByteFormat.string(size)))
                    .fixedSize(horizontal: false, vertical: true)
                if going.count == 1, let target = state.remover.trashTarget(for: going[0].path) {
                    Text(tr("It will be at %@", state.shortPath(target))).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle)
                }
            }
            if !request.refusals.isEmpty {
                Text(trn("%lld items stay where they are", request.refusals.count))
                    .foregroundStyle(.secondary)
                reasons(request.items.filter { request.refusals[$0.path] != nil }.prefix(4).map { ($0.path, request.refusals[$0.path] ?? "") })
            }
        }
    }

    /// Bytes on disk of what goes: measured on disk when ready (it also sees files the scan folded), else from the scan
    private var size: Int64 {
        guard request.refusals.isEmpty, let measure = state.removalMeasure else { return request.size }
        return max(measure.onDisk, request.size)
    }

    private var amounts: String {
        guard let measure = state.removalMeasure else { return tr("%@ on disk. Counting what will be freed...", ByteFormat.string(request.size)) }
        return tr("%@ on disk. About %@ will be freed", ByteFormat.string(size), ByteFormat.string(measure.freed))
    }

    private func reasons(_ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(rows, id: \.0) { path, reason in
                Text(tr("%@: %@", name(path), reason)).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }
}

/// What a removal or an undo did, one fact per line, at the bottom of the canvas
struct ToastView: View {
    let state: AppState
    let toast: Toast

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(toast.lines, id: \.self) { Text($0).lineLimit(2).truncationMode(.middle) }
                ForEach(toast.failures.prefix(6), id: \.self) { line in
                    Label(line, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        .lineLimit(3).truncationMode(.middle)
                }
                if toast.failures.count > 6 { Text(tr("and %lld more not removed", toast.failures.count - 6)).foregroundStyle(.secondary) }
            }
            .font(.callout)
            if toast.offersUndo, state.canUndo {
                Button(tr("Undo")) { state.undo() }
            }
            Button { state.toast = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(tr("Close"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 620)
        .floatingPanel(10)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }
}
