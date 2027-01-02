"""Temporary, CI only: several ways to keep the title bar at one height from the first moment on."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("            return WindowPlacement(CGPoint(", "            return WindowPlacement(size: CGSize(width: 1000, height: 650))\n            return WindowPlacement(CGPoint("),
    ("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated {
            for w in NSApp.windows where w.identifier?.rawValue.hasPrefix("main") == true {
                print("window \\(w.frame.size) layout \\(w.contentLayoutRect.size) items \\(w.toolbar?.items.map { $0.itemIdentifier.rawValue.suffix(28) + ($0.isHidden ? " hidden" : "") } ?? ["no toolbar"])"); fflush(stdout)
            }
        } }
'''),
])
sub("Sources/AgentROI/App/RootView.swift", [
    (".toolbar(removing: isReady ? nil : .sidebarToggle)", ".toolbar(removing: isReady || trial.contains(\"w-toggle\") || trial.contains(\"w-hide\") ? nil : .sidebarToggle)"),
    ("            .background(Ink.window)\n            .animation(", '''            .background { GeometryReader { p in Ink.window.onChange(of: [p.size.width, p.size.height, p.safeAreaInsets.top, p.safeAreaInsets.bottom], initial: true) { _, new in print("root \\(new) ready \\(isReady)"); fflush(stdout) } } }
            .modifier(ToolbarTrial(isReady: isReady))
            .animation('''),
])
open("Sources/AgentROI/App/RootView.swift", "a").write('''
private struct ToolbarTrial: ViewModifier {
    var isReady: Bool
    func body(content: Content) -> some View {
        if trial.contains("w-item") { content.toolbar { if !isReady { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) } } } }
        else if trial.contains("w-always") { content.toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) } } }
        else if trial.contains("w-visible") { content.toolbarVisibility(.visible, for: .windowToolbar) }
        else if trial.contains("w-hide") {
            content.onChange(of: isReady, initial: true) { _, ready in
                func apply() { for w in NSApp.windows { for item in w.toolbar?.items ?? [] where item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("toggleSidebar") { item.isHidden = !ready } } }
                apply(); DispatchQueue.main.async { apply() }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { apply() }
            }
        } else { plain(content) }
    }
    @ViewBuilder private func plain(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), trial.contains("w-plain") { content.toolbar { if !isReady { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }.sharedBackgroundVisibility(.hidden) } } }
        else { content }
        #else
        content
        #endif
    }
}
''')
