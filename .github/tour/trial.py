"""Temporary, CI only: several ways to build the sidebar, a small window, and the reason of an exception before the app stops."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("            return WindowPlacement(CGPoint(", "            if !trial.contains(\"big\") { return WindowPlacement(size: CGSize(width: 1000, height: 650)) }\n            return WindowPlacement(CGPoint("),
    ("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        let tell: @convention(block) (AnyObject, NSException) -> Void = { _, e in
            print("EXCEPTION \\(e.name.rawValue): \\(e.reason ?? "")"); for line in e.callStackSymbols.prefix(70) { print("  ", line) }; fflush(stdout); _exit(9)
        }
        class_replaceMethod(NSApplication.self, Selector(("_crashOnException:")), imp_implementationWithBlock(tell), "v@:@")
        var heights: [String] = []
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in MainActor.assumeIsolated {
            guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }), let content = w.contentView else { return }
            func visit(_ view: NSView, _ depth: Int) -> [String] {
                let wanted = view.constraints.filter { $0.firstAttribute == .height && $0.firstItem === view && $0.secondItem == nil && $0.constant > 80 }.map { "\\($0.relation == .greaterThanOrEqual ? ">=" : $0.relation == .equal ? "=" : "<=")\\(Int($0.constant))@\\(Int($0.priority.rawValue))" }
                let line = wanted.isEmpty && view.frame.height < 560 ? [] : ["\\(String(repeating: " ", count: depth))\\(String(describing: type(of: view)).prefix(60)) \\(Int(view.frame.width))x\\(Int(view.frame.height)) \\(wanted.joined(separator: " "))"]
                return line + (depth < 9 ? view.subviews.flatMap { visit($0, depth + 1) } : [])
            }
            let now = visit(content, 0); if now != heights { heights = now; if trial.contains("tree") { print("--- window \\(w.frame.size)"); now.prefix(40).forEach { print($0) }; fflush(stdout) } }
        } }
'''),
])
sub("Sources/AgentROI/App/RootView.swift", [
    ("            .background(Ink.window)\n            .animation(", '''            .background { GeometryReader { p in Ink.window.onChange(of: [p.size.width, p.size.height, p.safeAreaInsets.top, p.safeAreaInsets.bottom], initial: true) { _, new in if trial.contains("tree") { print("root \\(new) ready \\(isReady)"); fflush(stdout) } } } }
            .animation('''),
    ("""    var body: some View {
        List(selection: Binding<Screen?>""", """    @ViewBuilder var body: some View {
        if trial.contains("s-geo") { GeometryReader { p in rows.safeAreaInset(edge: .bottom) { foot }.frame(width: p.size.width, height: p.size.height) } }
        else if trial.contains("s-frame") { rows.safeAreaInset(edge: .bottom) { foot }.frame(minHeight: 0, maxHeight: .infinity, alignment: .top) }
        else if trial.contains("s-stack") { VStack(spacing: 0) { rows; foot } }
        else if trial.contains("s-over") { rows.overlay(alignment: .bottom) { foot } }
        else if trial.contains("s-none") { rows }
        else { rows.safeAreaInset(edge: .bottom) { foot } }
    }
    private var foot: some View { VStack(alignment: .leading, spacing: Gap.m) { AlertsButton(); status }.padding(Gap.m) }
    private var rows: some View {
        List(selection: Binding<Screen?>"""),
    ("""        .safeAreaInset(edge: .bottom) { VStack(alignment: .leading, spacing: Gap.m) { AlertsButton(); status }.padding(Gap.m) }
""", ""),
])
