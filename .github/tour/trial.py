"""Temporary, CI only: prints how big the window and its content are right after the first start, and tries ways to close the menu bar panel."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("            return WindowPlacement(CGPoint(", '''            print("placement asked: visible \\(screen), size \\(size)"); fflush(stdout)
            if trial.contains("size") { return WindowPlacement(size: size) }
            if trial.contains("nothing") { return WindowPlacement() }
            return WindowPlacement(CGPoint('''),
    ("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        for delay in [0.0, 0.2, 0.6, 2.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            for w in NSApp.windows where w.identifier?.rawValue.hasPrefix("main") == true {
                print("at \\(delay): frame \\(w.frame) content \\(w.contentView?.frame.size ?? .zero) layout \\(w.contentLayoutRect) min \\(w.minSize) contentMin \\(w.contentMinSize) toolbar \\(w.toolbar?.items.count ?? -1) \\(w.toolbar?.isVisible ?? false)"); fflush(stdout)
                if delay == 2, trial.contains("nudge") { let f = w.frame; w.setFrame(f.insetBy(dx: 0, dy: 1), display: false); w.setFrame(f, display: true); print("nudged: content \\(w.contentView?.frame.size ?? .zero) layout \\(w.contentLayoutRect)"); fflush(stdout) }
            }
        } }
'''),
])
sub("Sources/AgentROI/App/RootView.swift", [
    (".toolbar(removing: isReady ? nil : .sidebarToggle)", ".toolbar(removing: isReady || trial.contains(\"toggle\") ? nil : .sidebarToggle)"),
    ("            .background(Ink.window)\n            .animation(", '''            .background { GeometryReader { p in Ink.window.onChange(of: [p.size.width, p.size.height, p.safeAreaInsets.top, p.safeAreaInsets.bottom], initial: true) { _, new in print("root \\(new) ready \\(isReady)"); fflush(stdout) } } }
            .animation('''),
])
sub("Sources/AgentROI/Features/MenuBarView.swift", [
    ("    @State private var shown = false\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header", "    @State private var shown = false\n    @Environment(\\.dismiss) private var dismiss\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header"),
    ("        model.screen = screen\n        openWindow(id: \"main\")\n", '''        func button(_ view: NSView?) -> NSStatusBarButton? { view as? NSStatusBarButton ?? view?.subviews.lazy.compactMap { button($0) }.first }
        let found = NSApp.windows.lazy.compactMap { button($0.contentView) }.first
        print("WINDOWS status button \\(found != nil);", NSApp.windows.map { "\\(type(of: $0)) key \\($0.isKeyWindow) visible \\($0.isVisible)" }); fflush(stdout)
        if trial.contains("m-dismiss") { dismiss() }
        if trial.contains("m-order") { NSApp.keyWindow?.orderOut(nil) }
        if trial.contains("m-close") { NSApp.keyWindow?.close() }
        if trial.contains("m-click") { found?.performClick(nil) }
        if trial.contains("m-late") { DispatchQueue.main.async { found?.performClick(nil) } }
        model.screen = screen
        openWindow(id: "main")
'''),
])
