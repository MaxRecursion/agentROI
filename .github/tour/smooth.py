"""Temporary, CI only: lets the app report how long it takes from one frame to the next. SIGUSR1 prints and starts over."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/App/AgentROIApp.swift", [
    ("@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {\n", '''final class FrameLog: NSObject {
    nonisolated(unsafe) static let shared = FrameLog()
    var link: CADisplayLink?, last = 0.0, gaps: [Double] = [], source: DispatchSourceSignal?
    func start() {
        link = NSScreen.main?.displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
        signal(SIGUSR1, SIG_IGN); source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source?.setEventHandler { [self] in
            let s = gaps.sorted(); if s.count > 4 { print(String(format: "FRAMES %d in %.1f s, middle %.1f ms, 95%% under %.1f ms, longest %.1f ms, late %.0f%%", s.count, s.reduce(0, +) / 1000, s[s.count / 2], s[s.count * 95 / 100], s.last!, 100 * Double(s.filter { $0 > 25 }.count) / Double(s.count))) } else { print("FRAMES none") }
            fflush(stdout); gaps = []
        }
        source?.resume()
    }
    @objc func tick(_ link: CADisplayLink) { let now = CACurrentMediaTime(); if last > 0 { gaps.append((now - last) * 1000) }; last = now }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
'''),
    ("        let arguments = CommandLine.arguments\n", "        let arguments = CommandLine.arguments\n        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { FrameLog.shared.start() }\n"),
])
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", 'let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))\nenum Gap {')])
sub("Sources/AgentROI/Features/OverviewView.swift", [
    ("withAnimation(.interactiveSpring(duration: 0.3)) { model.scale = snapped }", "if trial.contains(\"n-anim\") { model.scale = snapped } else { withAnimation(.interactiveSpring(duration: 0.3)) { model.scale = snapped } }"),
    ("                ChosenMerger().frame(height: 330)", "                if trial.contains(\"n-merger\") { Color.clear.frame(height: 330) } else { ChosenMerger().frame(height: 330) }"),
])
sub("Sources/AgentROI/Features/AlternativesView.swift", [
    ("            ReplayChart(replay: dashboard.evaluator.replay(evaluation.plan, scale: model.scale))\n", "            if !trial.contains(\"n-chart\") { ReplayChart(replay: dashboard.evaluator.replay(evaluation.plan, scale: model.scale)) }\n"),
    ("                if let selected {\n", "                if let selected, !trial.contains(\"n-detail\") {\n"),
    ("ForEach(rows) { row in", "ForEach(trial.contains(\"n-rows\") ? Array(rows.prefix(3)) : rows) { row in"),
    ("let all = model.scale == 1 ?", "let all = model.scale == 1 || trial.contains(\"n-eval\") ?"),
])
