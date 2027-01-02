// Temporary: does the white strip above the sidebar come from a split view that arrives after the window?
import AppKit
import SwiftUI

let side = ProcessInfo.processInfo.environment["SIDE"] ?? ""
struct Split: View {
    @State private var place: Int? = 1
    var body: some View {
        NavigationSplitView {
            List(selection: $place) { ForEach(1..<7) { Label("Row \($0)", systemImage: "star").tag($0) } }.listStyle(.sidebar).navigationSplitViewColumnWidth(min: 190, ideal: 208, max: 250)
        } detail: { ScrollView { Text("Place \(place ?? 0)").padding(30).frame(maxWidth: .infinity, alignment: .leading) }.background(Color(red: 0.95, green: 0.96, blue: 0.97)) }
    }
}
struct Root: View {
    @State private var isLoaded = !side.contains("late")
    var body: some View {
        Group {
            if side.contains("cover") { Split().overlay { if !isLoaded { ZStack { Color.white; ProgressView() } } } }
            else if isLoaded { if side.contains("fade") { Split().transition(.opacity) } else { Split() } } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Color(red: 0.95, green: 0.96, blue: 0.97))
        .animation(side.contains("fade") ? .smooth(duration: 0.5) : nil, value: isLoaded)
        .preferredColorScheme(.light)
        .task { try? await Task.sleep(for: .seconds(0.4)); isLoaded = true }
    }
}
@main struct Control: App {
    init() { DispatchQueue.main.async { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) } }
    var body: some Scene {
        let window = Window("Control", id: "c") { Root().frame(minWidth: 960, minHeight: 600) }
        return window.windowStyle(.hiddenTitleBar)
    }
}
