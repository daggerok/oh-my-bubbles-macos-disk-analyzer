import AppKit
import BubbleCore
import SwiftUI

@main
struct OhMyBubbleApp: App {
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
                Button("Back") { state.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!state.canGoBack)
                Button("Forward") { state.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!state.canGoForward)
                Button("Enclosing Folder") { state.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(state.location == .disk)
                Button("Open") { state.openFocused() }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                    .disabled(state.location != .disk && state.focus == nil)
                Divider()
                Picker("Sort", selection: Bindable(state).sort) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button(state.location.path.isEmpty ? "Scan the Disk Again" : "Read This Folder Again") { state.rescan() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Scan the Whole Disk Again") { state.rescanAll() }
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
            }
            CommandGroup(after: .windowSize) {
                Button("Fit to Bubble") { WindowFit.fit(state.canvas) }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Remove") { state.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!state.canUndo)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("Copy Path") { state.copyCurrentPath() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(state.currentItem == nil)
                Divider()
                Button("Select All") { state.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                    .disabled(state.location == .disk)
                Button("Clear Selection") { state.clearSelection() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(state.selection.isEmpty)
                Divider()
                Button(state.selection.isEmpty ? "Remove..." : "Remove Selected...") { state.removeCurrent() }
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
        case .size: "Biggest in the middle"
        case .newest: "Newest in the middle"
        case .oldest: "Oldest in the middle"
        case .name: "By name"
        }
    }
}
