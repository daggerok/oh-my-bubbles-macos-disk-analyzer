import AppKit
import BubbleCore
import SwiftUI

/// Stop, the way the App Store shows a download: a ring that fills with the scan (it spins while nobody knows how
/// far it is) around a small square
struct StopRing: View {
    let state: AppState
    @State private var hovering = false
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        Button { state.stopScan() } label: {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2)
                if let fraction = state.scanFraction {
                    Circle().trim(from: 0, to: max(fraction, 0.04))
                        .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                } else {
                    TimelineView(.animation) { moment in
                        Circle().trim(from: 0, to: 0.28)
                            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(moment.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360))
                    }
                }
                Image(systemName: "stop.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(tint)
            }
            .frame(width: 19, height: 19)
            .scaleEffect(hovering ? 1.15 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tr("Stop scan"))
        .accessibilityLabel(tr("Stop scan"))
    }

    /// The folder color of the chosen color scheme
    private var tint: Color {
        let color = state.scheme.folder(depth: 0, dark: false)
        let deep = appearance == .dark ? state.scheme.folder(depth: 1, dark: true).scaled(1.25) : color.scaled(0.8)
        return Color(red: Double(deep.r), green: Double(deep.g), blue: Double(deep.b))
    }
}

/// Every folder the scan could not read. The user's own come first, they are a problem; what only macOS can read
/// is normal, shown neutral and folded
struct UnreadableList: View {
    let state: AppState
    @State private var all: [UnreadableFolders.Entry] = []
    @State private var filter = ""
    @State private var showsOthers = false
    @State private var copied = false
    @State private var folded: Set<String> = []

    var body: some View {
        let yours = UnreadableFolders.paths(all, of: .yours)
        let others = all.filter { $0.kind != .yours }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField(tr("Filter by a part of the path"), text: $filter).textFieldStyle(.roundedBorder)
                Button(copied ? tr("Copied") : tr("Copy list")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(all.map(\.path).sorted().joined(separator: "\n"), forType: .string)
                    copied = true
                }
            }
            List {
                if !yours.isEmpty {
                    Section {
                        // a row, not a part of the header: a header of a list cuts long text to one line
                        Text(state.limited
                            ? tr("They need Full Disk Access: click the lock in the toolbar. Their sizes are unknown and count as hidden space")
                            : tr("The permission of the folder does not let you in, or its disk is not connected. Their sizes are unknown and count as hidden space"))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).listRowSeparator(.hidden)
                        groups(yours)
                    } header: {
                        Text(trn("%lld of your folders could not be read", yours.count)).font(.headline)
                    }
                }
                if !others.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showsOthers) {
                            // whose they are, in plain words, each kind with its own list
                            part(tr("Another user of this Mac"), tr("The home and the temporary files of another account. Only that person can read them"), .otherUser)
                            part(tr("Admin tools"), tr("Programs an administrator installed keep their data closed: a VPN client, a security agent, an updater"), .adminTool)
                            part(tr("macOS"), tr("macOS keeps its own data here; only the system can read it"), .system)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(trn("%lld folders only macOS or their owners can read", others.count)).font(.headline)
                                Text(tr("They belong to macOS, to an admin tool or to another user of this Mac. This is normal, nothing of yours is there"))
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .frame(width: 560, height: 360)
        }
        .padding(14)
        .task { all = await state.unreadableFolders() }
        .onChange(of: filter) { if !filter.isEmpty { showsOthers = true } }
    }

    @ViewBuilder
    private func part(_ title: String, _ words: String, _ kind: UnreadableFolders.Kind) -> some View {
        let paths = UnreadableFolders.paths(all, of: kind)
        if !paths.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(title) · \(paths.count)").font(.subheadline.weight(.semibold))
                Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .listRowSeparator(.hidden)
            groups(paths)
        }
    }

    @ViewBuilder
    private func groups(_ paths: [String]) -> some View {
        ForEach(UnreadableFolders.groups(paths, filter: filter)) { group in
            // open from the start: every entry is in sight, a click on the parent folds its group
            DisclosureGroup(isExpanded: Binding(
                get: { !folded.contains(group.parent) },
                set: { open in if open { folded.remove(group.parent) } else { folded.insert(group.parent) } })
            ) {
                ForEach(group.paths, id: \.self) { path in
                    Text(path.split(separator: "/").last.map(String.init) ?? path).font(.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(path)
                }
            } label: {
                HStack {
                    Text(group.parent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(group.paths.count)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }
}
