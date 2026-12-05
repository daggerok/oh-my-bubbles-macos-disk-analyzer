import AppKit
import BubbleCore
import SwiftUI

@main
struct OhMyBubbleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState(options: LaunchOptions.parse(CommandLine.arguments))

    var body: some Scene {
        // one window; SwiftUI restores its size and position on the next launch
        Window("Oh my Bubble", id: "main") {
            ContentView(state: state)
                .frame(minWidth: 640, minHeight: 520)
        }
        .defaultSize(width: 1040, height: 800)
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
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Remove") { state.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!state.canUndo)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Remove...") { state.removeCurrent() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(state.pinned == nil && state.hover == nil)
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
