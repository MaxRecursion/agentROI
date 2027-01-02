// Temporary: which two-line buttons hear a click between their lines, and at their edge?
import AppKit
import SwiftUI

func log(_ text: String) { print(text); fflush(stdout) }
struct Bare: ButtonStyle {
    var fill = 0.0
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(Color.black.opacity(fill)).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}
struct Pill: View {
    var name: String, kind: String
    var body: some View {
        let button = Button { log("fired \(name) \(kind)") } label: {
            VStack(alignment: .leading, spacing: 1) { Text("\(name) \(kind)").font(.system(size: 12, weight: .semibold)); Text("₹1").font(.system(size: 11)) }
                .padding(.horizontal, 12).padding(.vertical, 7).contentShape(Rectangle()).fixedSize()
        }
        switch kind {
        case "plain": button.buttonStyle(.plain)
        case "bare": button.buttonStyle(Bare())
        case "filled": button.buttonStyle(Bare(fill: 0.001))
        case "outer": button.buttonStyle(Bare()).contentShape(Rectangle())
        default: button.buttonStyle(Bare()).onHover { _ in }
        }
    }
}
struct Row: View {
    var name: String
    var body: some View {
        let row = HStack { ForEach(["plain", "bare", "filled", "outer", "hover"], id: \.self) { Pill(name: name, kind: $0) } }.padding(6), shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        switch name {
        case "None": row
        case "Well": row.background(Color.gray.opacity(0.2), in: shape)
        case "Material": row.background(.ultraThinMaterial, in: shape).overlay(shape.strokeBorder(.gray, lineWidth: 1)).shadow(radius: 10)
        case "Overlay": row.overlay(shape.strokeBorder(.gray, lineWidth: 1))
        case "Shadow": row.background(Color.gray.opacity(0.2), in: shape).shadow(radius: 10)
        default:
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                if name == "Behind" { row.background { Color.clear.glassEffect(.regular, in: shape) } } else { row.glassEffect(.regular, in: shape) }
            } else { row.background(.ultraThinMaterial, in: shape) }
            #else
            row.background(.ultraThinMaterial, in: shape)
            #endif
        }
    }
}
@main struct Control: App {
    init() { DispatchQueue.main.async { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) } }
    var body: some Scene {
        Window("Control", id: "c") {
            NavigationSplitView { List { Text("Side") } } detail: {
                ScrollView { VStack(alignment: .leading, spacing: 14) { ForEach(["None", "Well", "Material", "Overlay", "Shadow", "Glass", "Behind"], id: \.self) { Row(name: $0) } }.padding(30) }
            }.frame(minWidth: 1000, minHeight: 640)
        }.windowStyle(.hiddenTitleBar)
    }
}
