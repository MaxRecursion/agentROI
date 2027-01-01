import AgentROICore
import AppKit
import SwiftUI

@main struct AgentROIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Agent ROI", id: "main") {
            RootView().environment(model).frame(minWidth: 960, minHeight: 600)
        }
        .defaultWindowPlacement { _, context in
            // Fits a small screen instead of hanging over its edges.
            let screen = context.defaultDisplay.visibleRect
            let size = CGSize(width: min(1_320, screen.width - 24), height: min(900, screen.height - 24))
            return WindowPlacement(CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2), size: size)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { AppCommands(model: model) }
        MenuBarExtra { MenuBarView().environment(model) } label: { MenuBarLabel().environment(model) }
            .menuBarExtraStyle(.window)
    }
}

/// The app lives on in the menu bar, so a command that shows something also brings back a closed window.
struct AppCommands: Commands {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) { Button("Add Subscription…") { show(.subscriptions); model.editing = .draft(.anthropic, fromPool: false) }.keyboardShortcut("n") }
        CommandGroup(replacing: .appSettings) { Button("Settings…") { show(.settings) }.keyboardShortcut(",") }
        CommandGroup(after: .importExport) {
            Button("Import Usage CSV…") { model.chooseCSV() }.keyboardShortcut("i")
            Button("Export Everything…") { model.exportJSON() }.keyboardShortcut("e")
        }
        CommandMenu("Go") {
            ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                Button(screen.title) { show(screen) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
            Button("Sync Now") { model.syncEverything() }.keyboardShortcut("r").disabled(model.isDemo)
            Button("Check Prices Now") { show(.market); model.checkMarketNow() }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(model.isDemo)
        }
    }
    private func show(_ screen: Screen) { model.screen = screen; openWindow(id: "main") }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--snapshots"), flag + 1 < arguments.count {
            let folder = URL(fileURLWithPath: arguments[flag + 1])
            Task { await Snapshots.write(to: folder); exit(0) }
            return
        }
        Task { await AppModel.shared.start(demo: arguments.contains("--demo")) }
        if Self.openedAtLogin { DispatchQueue.main.async { NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }.forEach { $0.close() } } }
    }
    /// The menu bar item keeps working after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    /// Waits for the last writes so a change made just before quitting isn't lost.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.hasPendingWrites else { return .terminateNow }
        Task { await AppModel.shared.flush(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    private static var openedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

extension AppModel { static let shared = AppModel() }
