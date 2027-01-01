import AgentROICore
import AppKit
import SwiftUI

/// Renders every screen with the sample account, for checking the design without clicking through it:
/// `"Agent ROI.app/Contents/MacOS/AgentROI" --snapshots <folder>`
@MainActor enum Snapshots {
    static func write(to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            for screen in Screen.allCases {
                let model = AppModel()
                await model.start(demo: true)
                model.edit { $0.appearance = appearance == .aqua ? .light : .dark }
                model.screen = screen
                await capture(RootView().environment(model), size: CGSize(width: 1_320, height: 1_500), appearance: appearance, to: folder.appending(path: "\(screen.rawValue)-\(suffix).png"))
            }
            let model = AppModel()
            await model.start(demo: true)
            await capture(MenuBarView().environment(model).background(Ink.window), size: CGSize(width: 340, height: 560), appearance: appearance, to: folder.appending(path: "menubar-\(suffix).png"))
            await capture(OnboardingView().environment(AppModel()), size: CGSize(width: 1_060, height: 760), appearance: appearance, to: folder.appending(path: "onboarding-\(suffix).png"))
        }
    }

    private static func capture(_ view: some View, size: CGSize, appearance: NSAppearance.Name, to file: URL) async {
        // On screen, because macOS pauses animations in windows nobody can see.
        let window = NSWindow(contentRect: CGRect(origin: NSScreen.main?.visibleFrame.origin ?? .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        window.orderFrontRegardless()
        // Long enough for the opening animations to settle.
        try? await Task.sleep(for: .seconds(2.5))
        host.layoutSubtreeIfNeeded()
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }
        window.close()
    }
}
