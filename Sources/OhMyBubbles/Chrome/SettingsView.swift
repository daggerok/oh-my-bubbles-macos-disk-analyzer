import BubbleCore
import SwiftUI

/// Everything that can be set, in the tabs of a standard macOS Settings window (owner request R29): each tab is a
/// form that scrolls, so the window is never taller than the screen. Each choice is kept in the user defaults of the app and works at once
struct SettingsView: View {
    @Bindable var state: AppState
    @State private var threads = min(Preferences.threads, Preferences.performanceCores)
    @State private var cleared = false

    var body: some View {
        TabView {
            pane(tr("General"), "gearshape") {
                Picker(tr("Language"), selection: $state.language) {
                    ForEach(Strings.Language.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker(tr("Appearance"), selection: $state.theme) {
                    Text(tr("Auto")).tag(Preferences.Theme.system)
                    Text(tr("Light")).tag(Preferences.Theme.light)
                    Text(tr("Dark")).tag(Preferences.Theme.dark)
                }
                .pickerStyle(.segmented)
                LabeledContent(tr("Colors")) { SchemePicker(scheme: $state.scheme) }
                Picker(tr("Bubbles per level"), selection: $state.bubbleLimit) {
                    ForEach([100, 250, 500, 1000], id: \.self) { Text("\($0)").tag($0) }
                }
                Toggle(tr("Open at the folder I was in"), isOn: $state.opensLastFolder)
            }
            pane(tr("Scanning"), "magnifyingglass") {
                Picker(tr("Scanner threads"), selection: $threads) {
                    Text(tr("Automatic (%lld)", Preferences.effectiveThreadsWhenAutomatic)).tag(0)
                    ForEach([1, 2, 4, 6, 8, 12, 16].filter { $0 <= Preferences.performanceCores }, id: \.self) { Text("\($0)").tag($0) }
                }
                .onChange(of: threads) { Preferences.threads = threads }
                Toggle(tr("Refresh the picture automatically"), isOn: $state.refreshesAutomatically)
                note(tr("Off: the app shows the last picture and reads the whole disk only when you press Cmd-Shift-R (or when there is no picture yet). On: it may also start a whole-disk scan by itself, at launch or when too much changed"))
                Toggle(tr("Follow changes on the disk"), isOn: $state.keepsFresh)
                note(tr("New, changed and removed files show by themselves, also those from the time the app was closed. Off: the picture changes only when you scan"))
                Toggle(tr("Look for duplicates"), isOn: $state.looksForDuplicates)
                note(tr("After a scan the app quietly compares files of 1 MB or more by content. It only reads, at low priority, and stops for a scan or a removal"))
                Toggle(tr("Limited mode"), isOn: $state.limitedMode)
                note(tr("Never asks for Full Disk Access: scans what macOS allows and shows protected folders as locked bubbles. Works from the next scan"))
            }
            pane(tr("Removal"), "trash") {
                Picker(tr("Removed items go"), selection: $state.permanent) {
                    Text(tr("To the Trash")).tag(false)
                    Text(tr("Away for good")).tag(true)
                }
                .pickerStyle(.segmented)
                Toggle(tr("Preselect safe items"), isOn: $state.preselectSafe)
                note(tr("When Suggestions open, the rows under \"Safe to remove\" are checked for you. Nothing is removed without your two confirmations"))
                note(state.permanent
                    ? tr("Removed for good: it cannot be put back. The app still asks twice")
                    : tr("In the Trash everything keeps its full path, so it can be put back. The app still asks twice"))
            }
            RemovedItemsPane(state: state)
                .tabItem { Label(tr("Removed items"), systemImage: "clock.arrow.circlepath") }
            pane(tr("Advanced"), "gearshape.2") {
                Toggle(tr("Show what the app itself uses"), isOn: $state.showsUsage)
                Picker(tr("Memory limit of the app"), selection: $state.memoryBudget) {
                    ForEach(ResourcePolicy.budgets, id: \.self) { Text(ByteFormat.string($0)).tag($0) }
                }
                note(tr("Memory and processor of the app in the status line. Close to the limit the app drops its lists, pauses the duplicate search and reads with fewer threads; at the limit it stops and says so. It also steps back when the Mac is busy, hot or on Low Power Mode"))
                LabeledContent(tr("Last scan on disk")) {
                    Button(cleared ? tr("Cleared") : tr("Clear cache")) {
                        state.clearCache()
                        cleared = true
                    }
                    .disabled(cleared)
                }
                note(tr("The cache lists the names of all files so the next launch is instant. It stays in your Library/Caches folder and never leaves this Mac"))
                LabeledContent(tr("Removal log")) {
                    Button(tr("Show in Finder")) { state.showRemovalLog() }
                        .disabled(state.removalLogFolder == nil)
                }
                note(tr("What was removed, when and where it went. Undo reads it. It never leaves this Mac"))
            }
        }
        // one size for every tab, lower than the smallest Mac screen; a longer tab scrolls inside
        .frame(width: 540, height: 430)
    }

    /// One tab: a grouped form that scrolls when it is longer than the window
    private func pane(_ title: String, _ icon: String, @ViewBuilder content: () -> some View) -> some View {
        Form { content() }
            .formStyle(.grouped)
            .tabItem { Label(title, systemImage: icon) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

/// The five color schemes as live swatches in the colors of the current appearance
struct SchemePicker: View {
    @Binding var scheme: BubbleScheme
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        HStack(spacing: 6) {
            ForEach(BubbleScheme.allCases, id: \.self) { item in
                Button { scheme = item } label: {
                    VStack(spacing: 4) {
                        SchemeSwatch(colors: item.sample(dark: appearance == .dark))
                        Text(item.title).font(.caption)
                    }
                    .padding(5)
                    .background(item == scheme ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(item == scheme ? Color.accentColor : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == scheme ? .isSelected : [])
            }
        }
    }
}

/// A handful of bubbles in the colors of one scheme: the folder in the middle, kinds around it
struct SchemeSwatch: View {
    let colors: [RGB]

    // x, y and radius of each bubble on a 56 x 40 field
    private static let spots: [(CGFloat, CGFloat, CGFloat)] = [(22, 20, 14), (43, 12, 8), (44, 30, 7), (8, 9, 6), (7, 28, 7), (31, 36, 4)]

    var body: some View {
        Canvas { context, _ in
            for (index, color) in colors.prefix(Self.spots.count).enumerated() {
                let (x, y, r) = Self.spots[index]
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Color(red: Double(color.r), green: Double(color.g), blue: Double(color.b))))
            }
        }
        .frame(width: 56, height: 42)
    }
}
