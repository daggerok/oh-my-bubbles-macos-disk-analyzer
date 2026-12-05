import BubbleCore
import SwiftUI

/// Everything about the bubble under the pointer
struct HoverCard: View {
    let hover: AppState.Hover
    let limited: Bool
    /// Set for the card of a clicked bubble: it gets the actions
    var state: AppState?

    var body: some View {
        let item = hover.item
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline).lineLimit(2)
            if !hover.path.isEmpty {
                Text(hover.path).font(.caption).foregroundStyle(.secondary).lineLimit(3).truncationMode(.middle)
            }
            row(tr("On disk"), ByteFormat.string(item.size))
            if item.logical != item.size, !item.flags.contains(.synthetic) {
                row(tr("Logical size"), ByteFormat.string(item.logical) + (item.flags.contains(.sparse) ? tr(", sparse") : ""))
            }
            if item.isDirectory, !item.flags.contains(.synthetic), item.items > 0 {
                row(tr("Files inside"), Int(item.items).formatted())
            }
            if item.mtime > 0, !item.flags.contains(.aggregate) {
                row(tr("Modified"), Date(timeIntervalSince1970: TimeInterval(item.mtime)).formatted(date: .abbreviated, time: .shortened))
            }
            ForEach(notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
            }
            if let state, item.isReal { actions(state, item) }
        }
        .padding(12)
        .frame(width: 300, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    }

    private func actions(_ state: AppState, _ item: LevelItem) -> some View {
        let verdict = state.protection(of: item)
        return VStack(alignment: .leading, spacing: 6) {
            if let reason = verdict.reason {
                Label(verdict.isBlocked ? tr("Cannot be removed: %@", reason) : reason, systemImage: verdict.isBlocked ? "lock" : "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(verdict.isBlocked ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if item.canOpen {
                    Button(item.isPackage ? tr("Show Contents") : tr("Open")) { state.open(item) }
                }
                Button(tr("Show in Finder")) { state.showInFinder(item) }
                Button(tr("Copy Path")) { state.copyPath(item) }
            }
            HStack(spacing: 6) {
                let chosen = state.selectionState(of: item) == .selected
                Button(chosen ? tr("Deselect") : tr("Select")) { state.toggleSelection(item) }
                    .disabled(verdict.isBlocked && !chosen)
                    .help(tr("Add it to the selection (also Cmd-click or X)"))
                Button(tr("Remove..."), role: .destructive) { state.requestRemoval(of: [item]) }
                    .disabled(verdict.isBlocked)
            }
        }
        .controlSize(.small)
        .padding(.top, 4)
    }

    private var title: String {
        hover.item.flags.contains(.aggregate) ? tr("%@ smaller items", Int(hover.item.items).formatted()) : hover.item.name
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    private var notes: [String] {
        let flags = hover.item.flags
        var notes: [String] = []
        if hover.item.id == LevelItem.syntheticBase + 1 { notes.append(tr("The sealed system volume. Read only, nothing here can be removed")) }
        if hover.item.id == LevelItem.syntheticBase + 2 { notes.append(tr("Swap, Preboot, Recovery and Update volumes of this disk")) }
        if hover.item.id == LevelItem.syntheticBase + 3 { notes.append(tr("Used space no folder accounts for: local snapshots, folders that could not be read, file system data")) }
        if flags.contains(.aggregate) { notes.append(tr("Too small to draw one by one. Click to see them")) }
        if flags.contains(.clone) { notes.append(tr("A clone: it shares its space with other copies of the same data. The space is counted once, at one of the copies")) }
        if flags.contains(.hardLink) { notes.append(tr("A hard link: one of several names of the same file. The space is counted once")) }
        if flags.contains(.unreadable) { notes.append(limited ? tr("Could not be read: needs Full Disk Access") : tr("Could not be read: needs administrator rights")) }
        if flags.contains(.locked) { notes.append(tr("Not opened in limited mode. Give Full Disk Access to see inside")) }
        if flags.contains(.mountPoint) { notes.append(tr("Another volume is mounted here, it is not part of this disk")) }
        if flags.contains(.dataless) { notes.append(tr("In iCloud, not on this Mac")) }
        if flags.contains(.restricted), !flags.contains(.synthetic), state == nil { notes.append(tr("Protected by macOS")) }
        if flags.contains(.package) { notes.append(state == nil ? tr("A package: Finder shows it as one item. Click for its actions") : tr("A package: Finder shows it as one item")) }
        return notes
    }
}

/// The one question of the app. macOS has no prompt for Full Disk Access, the user flips a switch in System Settings
struct AccessCard: View {
    let state: AppState

    var body: some View {
        VStack(spacing: 10) {
            Label(tr("Let Oh my Bubbles see the whole disk"), systemImage: "lock.open").font(.title3.bold())
            Text(state.card == .waiting
                ? tr("Turn on the switch next to Oh my Bubbles in Full Disk Access, then press Relaunch")
                : tr("Without Full Disk Access macOS hides Documents, Desktop, Mail, Photos and other folders, and the picture has holes. You turn it on once in System Settings, the app never asks again. Nothing leaves this Mac"))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(tr("Not now")) { state.answerNotNow() }
                if state.card == .waiting {
                    Button(tr("Open System Settings")) { state.openAccessSettings() }
                    Button(tr("Relaunch")) { state.relaunch() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(tr("Open System Settings")) { state.openAccessSettings() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            Text(tr("Not now scans what is allowed and shows the protected folders as locked bubbles"))
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
        }
        .padding(22)
        .frame(width: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
    }
}

struct SettingsView: View {
    @Bindable var state: AppState
    @State private var threads = Preferences.threads
    @State private var cleared = false
    @State private var language = Strings.Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
    private let started = Strings.Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system

    var body: some View {
        Form {
            Picker(tr("Appearance"), selection: $state.theme) {
                Text(tr("Like the system")).tag(Preferences.Theme.system)
                Text(tr("Light")).tag(Preferences.Theme.light)
                Text(tr("Dark")).tag(Preferences.Theme.dark)
            }
            Picker(tr("Language"), selection: $language) {
                Text(tr("Like the system")).tag(Strings.Language.system)
                Text("English").tag(Strings.Language.english)
                Text("Русский").tag(Strings.Language.russian)
            }
            .onChange(of: language) { UserDefaults.standard.set(language.rawValue, forKey: "language") }
            if language != started {
                Text(tr("The language changes the next time the app starts"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(tr("Follow changes on the disk"), isOn: $state.keepsFresh)
            Text(tr("New, changed and removed files show by themselves, also those from the time the app was closed. Off: the picture changes only when you scan"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(tr("Bubbles per level"), selection: $state.bubbleLimit) {
                ForEach([100, 250, 500, 1000], id: \.self) { Text("\($0)").tag($0) }
            }
            Picker(tr("Scanner threads"), selection: $threads) {
                Text(tr("Automatic (%lld)", Preferences.effectiveThreadsWhenAutomatic)).tag(0)
                ForEach([2, 4, 8, 12, 16], id: \.self) { Text("\($0)").tag($0) }
            }
            .onChange(of: threads) { Preferences.threads = threads }
            LabeledContent(tr("Last scan on disk")) {
                Button(cleared ? tr("Cleared") : tr("Clear cache")) {
                    state.clearCache()
                    cleared = true
                }
                .disabled(cleared)
            }
            Text(tr("The cache lists the names of all files so the next launch is instant. It stays in your Library/Caches folder and never leaves this Mac"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }
}
