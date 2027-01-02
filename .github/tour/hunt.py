"""Temporary, CI only: variants of whatever might make the layout run in circles, a count of its passes, and the reason of an exception."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("            return WindowPlacement(CGPoint(", "            if !trial.contains(\"big\") { return WindowPlacement(size: CGSize(width: 1000, height: 650)) }\n            return WindowPlacement(CGPoint("),
    ("@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {\n", '''/// How often the window's constraints are asked for again before the run loop gets to rest.
enum Passes {
    nonisolated(unsafe) static var now = 0
    nonisolated(unsafe) static var turns: [Int: Int] = [:]
    nonisolated(unsafe) static var source: DispatchSourceSignal?
    static func count() {
        let name = Selector(("_postWindowNeedsUpdateConstraints"))
        guard let method = class_getInstanceMethod(NSWindow.self, name) else { print("no such method"); return }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Call.self)
        let counted: @convention(block) (AnyObject) -> Void = { window in now += 1; original(window, name) }
        method_setImplementation(method, imp_implementationWithBlock(counted))
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 9_000_000) { _, _ in if now > 0 { turns[now, default: 0] += 1; now = 0 } }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        signal(SIGUSR1, SIG_IGN); source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source?.setEventHandler { report() }; source?.resume()
    }
    static func report() {
        let all = turns.keys.sorted()
        print("PASSES most \\(max(now, all.last ?? 0)); turns with 1-2: \\(all.filter { $0 < 3 }.map { turns[$0]! }.reduce(0, +)), 3-5: \\(all.filter { 3...5 ~= $0 }.map { turns[$0]! }.reduce(0, +)), 6-10: \\(all.filter { 6...10 ~= $0 }.map { turns[$0]! }.reduce(0, +)), 11-20: \\(all.filter { 11...20 ~= $0 }.map { turns[$0]! }.reduce(0, +)), more: \\(all.filter { $0 > 20 }.map { "\\($0)x\\(turns[$0]!)" }.joined(separator: " "))"); fflush(stdout)
    }
}

protocol Sized: NSView { var sizingOptions: NSHostingSizingOptions { get set } }
extension NSHostingView: Sized {}
/// Finds the hosting view around it, tells how it sizes itself, and can stop that.
struct Unsized: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); var view = superview
            while let v = view {
                if let host = v as? Sized { print("HOST", String(describing: type(of: v)).prefix(50), "sizing", host.sizingOptions.rawValue, "constraints", v.constraints.count); if trial.contains("sizing") { host.sizingOptions = [] }; break }
                view = v.superview
            }
            fflush(stdout)
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
struct Hosted<Content: View>: NSViewRepresentable {
    var content: Content
    func makeNSView(context: Context) -> NSHostingView<Content> { let view = NSHostingView(rootView: content); view.sizingOptions = []; return view }
    func updateNSView(_ view: NSHostingView<Content>, context: Context) { view.rootView = content }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSHostingView<Content>, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
'''),
    ("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        let tell: @convention(block) (AnyObject, NSException) -> Void = { _, e in
            print("EXCEPTION \\(e.name.rawValue): \\((e.reason ?? "").prefix(90))"); Passes.report(); _exit(9)
        }
        class_replaceMethod(NSApplication.self, Selector(("_crashOnException:")), imp_implementationWithBlock(tell), "v@:@")
        Passes.count()
        if trial.contains("views") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if let content = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true })?.contentView { for _ in 0..<400 { content.addSubview(NSView(frame: .zero)) }; print("added views"); fflush(stdout) } } }
'''),
])
sub("Sources/AgentROI/App/RootView.swift", [
    ("screen.id(model.screen).transition(still ? .opacity : .asymmetric(", "screen.id(model.screen).transition(trial.contains(\"t-none\") ? .identity : trial.contains(\"t-fade\") || still ? .opacity : .asymmetric("),
    (".animation(.smooth(duration: 0.35), value: model.screen)", ".animation(trial.contains(\"t-none\") ? nil : .smooth(duration: 0.35), value: model.screen)"),
    ("        } detail: {\n            VStack(spacing: 0) {", "        } detail: {\n            if trial.contains(\"d-host\") { Hosted(content: detail.environment(model)).ignoresSafeArea() } else { detail.background(Unsized()) }\n        }\n        .navigationSplitViewStyle(.balanced)\n    }\n\n    private var detail: some View {\n            VStack(spacing: 0) {"),
    ("            .background(Ink.window)\n        }\n        .navigationSplitViewStyle(.balanced)\n    }\n", "            .background(Ink.window)\n    }\n"),
])
sub("Sources/AgentROI/Features/MergerView.swift", [
    ("isFlowing: isAwake && !still && activity != .inactive, pulse: pulse)", "isFlowing: isAwake && !still && activity != .inactive && !trial.contains(\"m-still\"), pulse: trial.contains(\"m-still\") ? 0 : pulse)"),
    ("                guard !still, !ProcessInfo", "                guard !still, !trial.contains(\"m-still\"), !ProcessInfo"),
])
sub("Sources/AgentROI/Features/AlternativesView.swift", [("withAnimation(still ? nil : .spring(duration: 0.9, bounce: 0.08)) { drawn = 1 }", "withAnimation(still || trial.contains(\"c-still\") ? nil : .spring(duration: 0.9, bounce: 0.08)) { drawn = 1 }")])
