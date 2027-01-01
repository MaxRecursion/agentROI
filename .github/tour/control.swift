// Temporary: a minimal app with the same building blocks, to learn which ones stop a mouse click.
import AppKit
import Observation
import SwiftUI

enum Place: String, CaseIterable, Identifiable { case one, two, three; var id: String { rawValue } }
@Observable final class Model { var place = Place.one; var plan = "none" }
func log(_ text: String) { print(text); fflush(stdout) }

struct Lit: ViewModifier {
    @State private var spot: CGPoint?
    func body(content: Content) -> some View { content.onContinuousHover { if case .active(let p) = $0 { spot = p } else { spot = nil } }.background(Color.blue.opacity(spot == nil ? 0 : 0.02)) }
}
struct Dock: View {
    @Namespace private var space
    var name: String; var glass: Bool
    @State private var on = 0
    private func pill(_ n: Int) -> some View {
        Button { log("fired \(name) \(n)"); withAnimation { on = n } } label: {
            Text("\(name) \(n)").padding(8).background { if on == n { RoundedRectangle(cornerRadius: 9).fill(.blue.opacity(0.2)).matchedGeometryEffect(id: "c", in: space) } }.contentShape(Rectangle()).fixedSize()
        }.buttonStyle(.plain).help("help \(n)")
    }
    var body: some View {
        let row = HStack { pill(1); ScrollView(.horizontal, showsIndicators: false) { HStack { pill(2); pill(3) } }.mask { Rectangle() } }.padding(6)
        #if compiler(>=6.2)
        if glass { if #available(macOS 26.0, *) { row.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20)) } else { row } } else { row }
        #else
        if glass { row.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20)) } else { row }
        #endif
    }
}
struct Bar: View {
    @Environment(Model.self) private var model
    var body: some View {
        List(selection: Binding<Place?>(get: { model.place }, set: { if let p = $0 { log("fired row \(p)"); model.place = p } })) {
            ForEach(Place.allCases) { place in
                switch ProcessInfo.processInfo.environment["ROWS"] {
                case "badge-last": Label("Row \(place.rawValue)", systemImage: "star").tag(place).badge(place == .three ? 2 : 0)
                case "tag-last": Label("Row \(place.rawValue)", systemImage: "star").badge(place == .three ? 2 : 0).tag(place)
                default: Label("Row \(place.rawValue)", systemImage: "star").tag(place)
                }
            }
        }.listStyle(.sidebar)
    }
}
struct Root: View {
    @Environment(Model.self) private var model
    var body: some View {
        NavigationSplitView { Bar() } detail: {
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                Button("Standard") { log("fired Standard") }
                Button("Plain") { log("fired Plain") }.buttonStyle(.plain)
                Dock(name: "Bare", glass: false)
                Dock(name: "Glass", glass: true)
                Dock(name: "Lit", glass: true).modifier(Lit())
                Text("Place \(model.place.rawValue)")
            }.padding(30).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
@main struct Control: App {
    @State private var model = Model()
    init() {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in
                let hit = e.window?.contentView?.superview?.hitTest(e.locationInWindow)
                log("   event \(e.type == .leftMouseDown ? "down" : "up") clicks \(e.clickCount) number \(e.eventNumber) key \(e.window?.isKeyWindow ?? false) hit \(hit.map { String(describing: type(of: $0)).prefix(60) } ?? "nothing")"); return e
            }
        }
    }
    var body: some Scene { Window("Control", id: "c") { Root().environment(model).frame(minWidth: 800, minHeight: 500) }.windowStyle(.hiddenTitleBar) }
}
