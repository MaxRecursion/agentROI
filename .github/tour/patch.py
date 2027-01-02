"""Temporary, CI only: switches parts of a throwaway copy of the app off, to find what takes the clicks meant for the plan picker."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", '''let trial = Set((ProcessInfo.processInfo.environment["TRIAL"] ?? "").split(separator: ",").map(String.init))
/// True when a part is switched off. "all" switches everything off, and "+name" puts one part back.
func off(_ name: String) -> Bool { trial.contains(name) || trial.contains("all") && !trial.contains("+" + name) }
extension View {
    @ViewBuilder func unless<V: View>(_ name: String, @ViewBuilder _ change: (Self) -> V) -> some View { if off(name) { self } else { change(self) } }
}
enum Gap {''')])
sub("Sources/AgentROI/Features/OverviewView.swift", [
    ("                    LiveUsage(dashboard: dashboard)\n                    HStack(alignment: .top, spacing: Gap.xl) {\n", "                    if !off(\"rest\") { LiveUsage(dashboard: dashboard) }\n                    if !off(\"rest\") { HStack(alignment: .top, spacing: Gap.xl) {\n"),
    (".frame(width: 360) }\n                    }\n", ".frame(width: 360) }\n                    } }\n"),
    ("            AnswerHeader(headline:", "            if !off(\"header\") { AnswerHeader(headline:"),
    ("dashboard.report.evaluation(dashboard.report.headline.planID))\n", "dashboard.report.evaluation(dashboard.report.headline.planID)) }\n"),
    ("                ChosenMerger().frame(height: 330)\n", "                if off(\"merger\") { Color.clear.frame(height: 330) } else { ChosenMerger().frame(height: 330) }\n"),
    ("                    WorkloadControl().frame(maxWidth: .infinity)\n", "                    if !off(\"workload\") { WorkloadControl().frame(maxWidth: .infinity) }\n"),
    ("                    SelectedPlanFacts().frame(maxWidth: .infinity, alignment: .topLeading)\n", "                    if !off(\"facts\") { SelectedPlanFacts().frame(maxWidth: .infinity, alignment: .topLeading) }\n"),
    ("        .pointerLight()\n", "        .unless(\"light\") { $0.pointerLight() }\n"),
    ("            ScrollView(.horizontal, showsIndicators: false) {\n                HStack(spacing: 2) { ForEach(choices) { pill($0) } }.padding(.trailing, Gap.l)\n            }\n            .mask {", "            if off(\"scroll\") { HStack(spacing: 2) { ForEach(Array(choices.prefix(4))) { pill($0) } }; Spacer() } else { ScrollView(.horizontal, showsIndicators: false) {\n                HStack(spacing: 2) { ForEach(choices) { pill($0) } }.padding(.trailing, Gap.l)\n            }\n            .mask {"),
    (".frame(width: 28) } }\n            Button(\"Compare all\")", ".frame(width: 28) } } } }\n            Button(\"Compare all\")"),
    ("        .floatingGlass(radius: 22)\n    }\n\n    private func pill", "        .unless(\"glass\") { view in if trial.contains(\"noglass\") { view } else if trial.contains(\"behind\") { view.background { Color.clear.floatingGlass(radius: 22) } } else { view.floatingGlass(radius: 22) } }\n    }\n\n    private func pill"),
    ("            .mask { HStack(spacing: 0) {", "            .unless(\"mask\") { $0.mask { HStack(spacing: 0) {"),
    (".strokeBorder(Ink.blue.opacity(0.55), lineWidth: 1)).matchedGeometryEffect(", ".strokeBorder(Ink.blue.opacity(0.55), lineWidth: 1)).unless(\"match\") { $0.matchedGeometryEffect("),
    ("in: space) } }\n", "in: space) } } }\n"),
    ("            .contentShape(Rectangle())\n            .fixedSize()\n", "            .unless(\"shape\") { $0.contentShape(Rectangle()) }\n            .unless(\"fixed\") { $0.fixedSize() }\n"),
    ("        .help(evaluation.map {", "        .unless(\"help\") { $0.help(evaluation.map {"),
    ("?? \"What you pay today\")\n        .accessibilityAddTraits(isOn ? .isSelected : [])\n", "?? \"What you pay today\") }\n        .unless(\"traits\") { $0.accessibilityAddTraits(isOn ? .isSelected : []) }\n"),
    ("            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n", '            print("FIRED \\(evaluation?.id ?? "today")"); fflush(stdout)\n            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n'),
])
sub("Sources/AgentROI/App/RootView.swift", [
    ("            .overlay(alignment: .bottom) { NoticeView().padding(.bottom, Gap.l) }\n", "            .unless(\"notice\") { $0.overlay(alignment: .bottom) { NoticeView().padding(.bottom, Gap.l) } }\n"),
    ("if isReady { screen.id(model.screen).transition(", "if isReady { if off(\"moves\") { screen } else { screen.id(model.screen).transition("),
    ("removal: .opacity)) }\n", "removal: .opacity)) } }\n"),
    ("            .overlay { if !isReady { first.transition(.opacity) } }\n", "            .unless(\"first\") { $0.overlay { if !isReady { first.transition(.opacity) } } }\n"),
])
sub("Sources/AgentROI/Features/SubscriptionsView.swift", [("            Button { withAnimation(.settle) { isOpen.toggle() } } label: {\n", '            Button { print("FIRED row \\(item.name)"); fflush(stdout); withAnimation(.settle) { isOpen.toggle() } } label: {\n')])
# "glass" must survive "all": without it everything works, which is known.
s = open("Sources/AgentROI/DesignSystem/Theme.swift").read()
s = s.replace('func off(_ name: String) -> Bool { trial.contains(name)', 'func off(_ name: String) -> Bool { name != "glass" && (trial.contains(name)').replace('trial.contains("+" + name) }', 'trial.contains("+" + name)) }')
open("Sources/AgentROI/DesignSystem/Theme.swift", "w").write(s)
# How does the menu bar panel close, so that the next click opens it again?
sub("Sources/AgentROI/Features/MenuBarView.swift", [
    ("    @State private var shown = false\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header", "    @State private var shown = false\n    @Environment(\\.dismiss) private var dismiss\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header"),
    ("        model.screen = screen\n        openWindow(id: \"main\")\n", '''        func button(_ view: NSView?) -> NSStatusBarButton? { view as? NSStatusBarButton ?? view?.subviews.lazy.compactMap { button($0) }.first }
        let found = NSApp.windows.lazy.compactMap { button($0.contentView) }.first
        print("WINDOWS status button \\(found != nil);", NSApp.windows.map { "\\(type(of: $0)) key \\($0.isKeyWindow) visible \\($0.isVisible)" }); fflush(stdout)
        if trial.contains("m-dismiss") { dismiss() }
        if trial.contains("m-order") { NSApp.keyWindow?.orderOut(nil) }
        if trial.contains("m-close") { NSApp.keyWindow?.close() }
        if trial.contains("m-click") { found?.performClick(nil) }
        model.screen = screen
        openWindow(id: "main")
'''),
])
