"""Temporary, CI only: adds switches to a throwaway copy of the app, to find what stops clicks on the plan picker."""
import re
def sub(p, pairs):
    s = open(p).read()
    for a, b in pairs:
        assert s.count(a) == 1, (p, s.count(a), a[:90]); s = s.replace(a, b)
    open(p, "w").write(s)
sub("Sources/AgentROI/DesignSystem/Theme.swift", [("enum Gap {", '''let trial = ProcessInfo.processInfo.environment["TRIAL"] ?? ""
extension View {
    @ViewBuilder func unless<V: View>(_ name: String, _ change: (Self) -> V) -> some View { if trial == name { self } else { change(self) } }
}
enum Gap {''')])
o = "Sources/AgentROI/Features/OverviewView.swift"
sub(o, [
    ("        .pointerLight()\n", '        .unless("light") { $0.pointerLight() }\n'),
    ("                MergerView(sources: sources(dashboard), target: target).frame(height: 330)\n", '                if trial == "merger" { Text("target \\(target?.name ?? "none")").frame(height: 330) } else { MergerView(sources: sources(dashboard), target: target).frame(height: 330) }\n'),
    ("                    WorkloadControl().frame(maxWidth: .infinity)\n", '                    if trial != "workload" { WorkloadControl().frame(maxWidth: .infinity) }\n'),
    ("        .floatingGlass(radius: 22)\n    }\n\n    private func pill", '        .unless("glass") { $0.floatingGlass(radius: 22) }\n    }\n\n    private func pill'),
    ("            .mask { HStack(spacing: 0) { Rectangle(); LinearGradient", '            .unless("mask") { $0.mask { HStack(spacing: 0) { Rectangle(); LinearGradient'),
    (".frame(width: 28) } }\n            Button(\"Compare all\")", ".frame(width: 28) } } }\n            Button(\"Compare all\")"),
    ("        .buttonStyle(.plain)\n        .help(evaluation.map { \"\\($0.plan.name): \\($0.verdict.title.lowercased())\" } ?? \"What you pay today\")\n        .accessibilityAddTraits(isOn ? .isSelected : [])\n",
     "        .unless(\"plain\") { $0.buttonStyle(.plain) }\n        .unless(\"help\") { $0.help(evaluation.map { \"\\($0.plan.name): \\($0.verdict.title.lowercased())\" } ?? \"What you pay today\") }\n        .unless(\"traits\") { $0.accessibilityAddTraits(isOn ? .isSelected : []) }\n"),
    ("            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n", '            print("FIRED \\(evaluation?.id ?? "today")"); fflush(stdout)\n            withAnimation(.merge) { model.selectedPlanID = evaluation?.id ?? AppModel.today }\n'),
    (".matchedGeometryEffect(id: \"choice\", in: space) } }\n            .contentShape(Rectangle())\n            .fixedSize()\n", ".unless(\"match\") { $0.matchedGeometryEffect(id: \"choice\", in: space) } } }\n            .unless(\"shape\") { $0.contentShape(Rectangle()) }\n            .unless(\"fixed\") { $0.fixedSize() }\n"),
])
sub("Sources/AgentROI/App/AgentROIApp.swift", [("        let arguments = CommandLine.arguments\n", '''        let arguments = CommandLine.arguments
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in
            var chain: [String] = [], view = e.window?.contentView?.superview?.hitTest(e.locationInWindow)
            while let v = view, chain.count < 5 { chain.append(String(describing: type(of: v)).prefix(44) + " \\(Int(v.frame.width))×\\(Int(v.frame.height))"); view = v.superview }
            print("EVENT \\(e.type == .leftMouseDown ? "down" : "up") key \\(e.window?.isKeyWindow ?? false) at \\(Int(e.locationInWindow.x)),\\(Int(e.locationInWindow.y)):", chain.joined(separator: " < ")); fflush(stdout); return e
        }
''')])
