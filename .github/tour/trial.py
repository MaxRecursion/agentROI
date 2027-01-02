"""Temporary, CI only: counts layout passes and frames, and adds variants of whatever might make the layout run in circles."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("            return WindowPlacement(CGPoint(", "            if trial.contains(\"small\") { return WindowPlacement(size: CGSize(width: 1000, height: 650)) }\n            return WindowPlacement(CGPoint("),
    ("@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {\n", '''/// Passes of the window's constraints and layout in one turn of the run loop, and the time between frames.
@MainActor final class Watch: NSObject {
    struct Turn { var passes = 0, layouts = 0, posts = 0, began = 0.0, ms = 0.0 }
    static let shared = Watch()
    nonisolated(unsafe) static var now = Turn(), most = Turn(), samples = 0, askers: [String: Int] = [:], sources: [DispatchSourceSignal] = []
    var link: CADisplayLink?, last = 0.0, gaps: [Double] = []

    static func wrap(_ type: AnyClass, _ name: String, _ body: @escaping (AnyObject) -> Void) {
        let selector = Selector((name)); guard let method = class_getInstanceMethod(type, selector) else { print("no method", name); return }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Call.self)
        let block: @convention(block) (AnyObject) -> Void = { object in body(object); original(object, selector) }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
    static func on(_ name: Int32, _ body: @escaping () -> Void) {
        signal(name, SIG_IGN); let source = DispatchSource.makeSignalSource(signal: name, queue: .main); source.setEventHandler { body(); fflush(stdout) }; source.resume(); sources.append(source)
    }
    static func isMain(_ window: AnyObject) -> Bool { (window as? NSWindow)?.identifier?.rawValue.hasPrefix("main") == true }
    static func start() {
        wrap(NSWindow.self, "updateConstraintsIfNeeded") { window in
            guard isMain(window) else { return }
            if now.passes == 0 { now.began = CACurrentMediaTime() }; now.passes += 1
            if now.passes == 14, samples < 3, trial.contains("trace"), let folder = ProcessInfo.processInfo.environment["TRACES"] {
                samples += 1; let tool = Process(); tool.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
                tool.arguments = ["\\(getpid())", "2", "1", "-file", "\\(folder)/loop-\\(trial.sorted().joined(separator: "-"))-\\(samples).txt"]; tool.standardOutput = FileHandle.nullDevice; tool.standardError = FileHandle.nullDevice; try? tool.run()
            }
        }
        wrap(NSWindow.self, "layoutIfNeeded") { if isMain($0) { now.layouts += 1 } }
        wrap(NSWindow.self, "_postWindowNeedsUpdateConstraints") { if isMain($0) { now.posts += 1 } }
        let selector = Selector(("setNeedsUpdateConstraints:"))
        if let method = class_getInstanceMethod(NSView.self, selector) {
            typealias Call = @convention(c) (AnyObject, Selector, ObjCBool) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Call.self)
            let block: @convention(block) (AnyObject, ObjCBool) -> Void = { view, flag in if flag.boolValue, now.passes >= 10 { askers[String(String(describing: type(of: view)).prefix(70)), default: 0] += 1 }; original(view, selector, flag) }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 9_000_000) { _, _ in
            if now.passes > 0 { now.ms = (CACurrentMediaTime() - now.began) * 1000; if now.passes > most.passes { most = now } }; now = Turn()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        on(SIGUSR2) { if let path = ProcessInfo.processInfo.environment["TURNS"] { try? "\\(most.passes) \\(most.layouts) \\(most.posts) \\(Int(most.ms))".write(toFile: path, atomically: true, encoding: .utf8) }; most = Turn() }
        on(SIGUSR1) { shared.report() }
        on(SIGINFO) { print("ASKERS", askers.sorted { $0.value > $1.value }.prefix(6).map { "\\($0.value)x \\($0.key)" }.joined(separator: " | ")) }
        if trial.contains("views") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if let content = NSApp.windows.first(where: isMain)?.contentView { for _ in 0..<400 { content.addSubview(NSView(frame: .zero)) } } } }
        if trial.contains("frames") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { shared.link = NSScreen.main?.displayLink(target: shared, selector: #selector(tick)); shared.link?.add(to: .main, forMode: .common) } }
    }
    func report() {
        let s = gaps.sorted(); gaps = []
        if s.count > 4 { print(String(format: "FRAMES %d in %.1f s, middle %.1f ms, 95%% under %.1f ms, longest %.1f ms, late %.0f%%, most passes %d in %d ms", s.count, s.reduce(0, +) / 1000, s[s.count / 2], s[s.count * 95 / 100], s.last!, 100 * Double(s.filter { $0 > 25 }.count) / Double(s.count), Watch.most.passes, Int(Watch.most.ms))) } else { print("FRAMES none") }
        Watch.most = Turn()
    }
    @objc func tick(_ link: CADisplayLink) { let now = CACurrentMediaTime(); if last > 0 { gaps.append((now - last) * 1000) }; last = now }
}

protocol Sized: NSView { var sizingOptions: NSHostingSizingOptions { get set } }
extension NSHostingView: Sized {}
struct Unsized: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); var view = superview
            while let v = view { if let host = v as? Sized { if trial.contains("sizing") { host.sizingOptions = [] }; break }; view = v.superview }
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
struct Entrance: ViewModifier {
    @State private var isIn = false
    func body(content: Content) -> some View { content.opacity(isIn ? 1 : 0).offset(y: isIn ? 0 : 10).onAppear { withAnimation(.smooth(duration: 0.35)) { isIn = true } } }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
'''),
    ("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        let tell: @convention(block) (AnyObject, NSException) -> Void = { _, e in print("EXCEPTION \\(e.name.rawValue): \\((e.reason ?? "").prefix(90))"); fflush(stdout); _exit(9) }
        class_replaceMethod(NSApplication.self, Selector(("_crashOnException:")), imp_implementationWithBlock(tell), "v@:@")
        Watch.start()
'''),
])
sub("Sources/AgentROI/App/RootView.swift", [
    ("                    if isReady { screen.id(model.screen).transition(", "                    if isReady, trial.contains(\"enter\") { screen.modifier(Entrance()).id(model.screen).transition(.identity) }\n                    else if isReady { screen.id(model.screen).transition(trial.contains(\"t-none\") ? .identity : "),
    (".animation(.smooth(duration: 0.35), value: model.screen)", ".animation(trial.contains(\"t-none\") || trial.contains(\"enter\") ? nil : .smooth(duration: 0.35), value: model.screen)"),
    ("        } detail: {\n            VStack(spacing: 0) {", "        } detail: {\n            if trial.contains(\"d-host\") { Hosted(content: detail.environment(model)).ignoresSafeArea() } else { detail.background { Unsized() } }\n        }\n        .navigationSplitViewStyle(.balanced)\n    }\n\n    private var detail: some View {\n            VStack(spacing: 0) {"),
    ("            .background(Ink.window)\n        }\n        .navigationSplitViewStyle(.balanced)\n    }\n", "            .background(Ink.window)\n    }\n"),
])
sub("Sources/AgentROI/Features/OverviewView.swift", [
    ("            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }", "            withAnimation(trial.contains(\"m-none\") ? nil : .merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }"),
    (".matchedGeometryEffect(id: \"choice\", in: space)", ".matchedGeometryEffect(id: trial.contains(\"x-match\") ? evaluation?.id ?? \"today\" : \"choice\", in: space)"),
    ("                ChosenMerger().frame(height: 330)", "                if trial.contains(\"n-merger\") { Color.clear.frame(height: 330) } else { ChosenMerger().frame(height: 330) }"),
])
sub("Sources/AgentROI/Features/AlternativesView.swift", [
    ("            ReplayChart(replay: dashboard.evaluator.replay(evaluation.plan, scale: model.scale))\n", "            if !trial.contains(\"n-chart\") { ReplayChart(replay: dashboard.evaluator.replay(evaluation.plan, scale: model.scale)) }\n"),
    ("                if let selected {\n", "                if let selected, !trial.contains(\"n-detail\") {\n"),
    ("ForEach(rows) { row in", "ForEach(trial.contains(\"n-rows\") ? Array(rows.prefix(3)) : rows) { row in"),
])
