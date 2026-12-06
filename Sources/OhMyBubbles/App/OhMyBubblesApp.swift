import AppKit
import BubbleCore
import SwiftUI

@main
struct OhMyBubblesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState(options: LaunchOptions.parse(CommandLine.arguments))

    var body: some Scene {
        // one window; SwiftUI restores its size and position on the next launch
        Window("Oh my Bubbles", id: "main") {
            ContentView(state: state)
                .frame(minWidth: 640, minHeight: 520)
        }
        // the first picture is a circle, so the canvas starts as a square (owner request R13). Only the default:
        // the window moves and resizes freely and SwiftUI restores what the user chose
        .defaultSize(WindowFit.defaultContentSize())
        .defaultPosition(.center)
        .commands {
            CommandGroup(after: .toolbar) {
                Button(tr("Back (also Left Arrow or Delete)")) { state.goBack(byKeyboard: true) }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!state.canGoBack)
                Button(tr("Forward (also Right Arrow)")) { state.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!state.canGoForward)
                Button(tr("Enclosing Folder")) { state.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(state.location == .disk)
                Button(tr("Open (also Return)")) { state.openFocused() }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                    .disabled(state.location != .disk && state.focus == nil)
                // the arrows themselves belong to the canvas, so that text fields keep theirs: the menu only names them
                Button(tr("Next Item (Down Arrow)")) { state.key(.down) }
                    .disabled(state.location == .disk)
                Button(tr("Previous Item (Up Arrow)")) { state.key(.up) }
                    .disabled(state.location == .disk)
                Divider()
                Picker(tr("Sort"), selection: Bindable(state).sort) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button(state.location.path.isEmpty ? tr("Scan the Disk Again") : tr("Read This Folder Again")) { state.rescan() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(tr("Scan the Whole Disk Again")) { state.rescanAll() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
            }
            CommandGroup(replacing: .newItem) {
                Button(tr("Scan Folder...")) { state.chooseFolder() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .textEditing) {
                Button(tr("Find by Name")) { state.toggleSearch() }
                    .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .sidebar) {
                Button(state.showsList ? tr("Hide List") : tr("Show List")) { state.showsList.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button(state.showsDuplicates ? tr("Hide Duplicates") : tr("Show Duplicates")) { state.toggleDuplicates() }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                Button(state.showsSuggestions ? tr("Hide Suggestions") : tr("Show Suggestions")) { state.toggleSuggestions() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
            }
            CommandGroup(after: .windowSize) {
                Button(tr("Fit to Bubble")) { WindowFit.fit(state.canvas) }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .undoRedo) {
                Button(tr("Undo Remove")) { state.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!state.canUndo)
            }
            CommandGroup(replacing: .pasteboard) {
                Button(tr("Copy Path")) { state.copyCurrentPath() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(state.currentItem == nil)
                Divider()
                Button(tr("Select All")) { state.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                    .disabled(state.location == .disk)
                Button(tr("Clear Selection")) { state.clearSelection() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(state.selection.isEmpty)
                Divider()
                Button(state.selection.isEmpty ? tr("Remove...") : tr("Remove Selected...")) { state.removeCurrent() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(state.selection.isEmpty && state.currentItem == nil)
            }
        }
        Settings {
            SettingsView(state: state)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // started as a bare binary (swift run, smoke check) there is no bundle to make it a regular app.
        // The bundle is activated by `open` itself, and `open -g` must be able to keep it in the background
        guard Bundle.main.bundleIdentifier == nil else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension SortMode {
    var title: String {
        switch self {
        case .size: tr("Biggest in the middle")
        case .newest: tr("Newest in the middle")
        case .oldest: tr("Oldest in the middle")
        case .name: tr("By name")
        }
    }
}
