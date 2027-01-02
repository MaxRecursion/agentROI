"""Temporary, CI only: adds switches to a throwaway copy of the app, to find what makes the space around a label deaf."""
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", '''let trial = ProcessInfo.processInfo.environment["TRIAL"] ?? ""
enum Gap {''')])
sub("Sources/AgentROI/DesignSystem/Controls.swift", [('''        configuration.label
            .padding(reach).contentShape(Rectangle()).padding(-reach)
''', '''        Group {
            switch trial {
            case "fill": configuration.label.padding(reach).background(Color.black.opacity(0.001)).padding(-reach)
            case "fillshape": configuration.label.padding(reach).background(Color.black.opacity(0.001)).contentShape(Rectangle()).padding(-reach)
            case "over": configuration.label.padding(reach).overlay(Color.black.opacity(0.001)).padding(-reach)
            case "hover": configuration.label.padding(reach).contentShape(Rectangle()).onHover { _ in }.padding(-reach)
            case "interaction": configuration.label.padding(reach).contentShape(.interaction, Rectangle()).padding(-reach)
            case "nopad": configuration.label.contentShape(Rectangle())
            case "group": configuration.label.padding(reach).contentShape(Rectangle()).padding(-reach).geometryGroup()
            default: configuration.label.padding(reach).contentShape(Rectangle()).padding(-reach)
            }
        }
''')])
sub("Sources/AgentROI/Features/OverviewView.swift", [
    ("            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n", '            print("FIRED \\(evaluation?.id ?? "today")"); fflush(stdout)\n            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n'),
])
sub("Sources/AgentROI/Features/SubscriptionsView.swift", [("            Button { withAnimation(.settle) { isOpen.toggle() } } label: {\n", '            Button { print("ROW \\(item.name)"); fflush(stdout); withAnimation(.settle) { isOpen.toggle() } } label: {\n')])
sub("Sources/AgentROI/App/AppModel.swift", [("        withAnimation(.smooth(duration: 0.6)) {\n            dashboard = result\n", '        withAnimation(trial == "still" ? nil : .smooth(duration: 0.6)) {\n            dashboard = result\n')])
# How does the menu bar panel close, so that the next click opens it again?
sub("Sources/AgentROI/Features/MenuBarView.swift", [
    ("    @State private var shown = false\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header", "    @State private var shown = false\n    @Environment(\\.dismiss) private var dismiss\n\n    var body: some View {\n        VStack(alignment: .leading, spacing: Gap.l) {\n            header"),
    ("        model.screen = screen\n        openWindow(id: \"main\")\n", '''        switch trial {
        case "m-dismiss": dismiss()
        case "m-order": NSApp.keyWindow?.orderOut(nil)
        case "m-close": NSApp.keyWindow?.close()
        case "m-click":
            func button(_ view: NSView?) -> NSStatusBarButton? { view as? NSStatusBarButton ?? view?.subviews.lazy.compactMap { button($0) }.first }
            let found = NSApp.windows.lazy.compactMap { button($0.contentView) }.first
            print("status button \\(found != nil), windows", NSApp.windows.map { "\\(type(of: $0))" }); fflush(stdout); found?.performClick(nil)
        default: print("windows", NSApp.windows.map { "\\(type(of: $0)) key \\($0.isKeyWindow)" }); fflush(stdout)
        }
        model.screen = screen
        openWindow(id: "main")
'''),
])
