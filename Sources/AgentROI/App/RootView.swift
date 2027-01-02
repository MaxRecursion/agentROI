import AgentROICore
import AppKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // The split view is there from the start, under whatever comes first. On macOS 26, one that arrives after its
        // window gets a pale strip above the sidebar.
        main
            .disabled(!isReady).accessibilityHidden(!isReady)
            .overlay { if !isReady { first.transition(.opacity) } }
            .background(Ink.window)
            .animation(still ? nil : .smooth(duration: 0.5), value: isReady)
            .overlay(alignment: .bottom) { NoticeView().padding(.bottom, Gap.l) }
            .onAppear { model.showWindow = { openWindow(id: "main"); NSApp.activate() } }
            .preferredColorScheme(model.preferences.appearance == .system ? nil : model.preferences.appearance == .dark ? .dark : .light)
            .sheet(item: Binding(get: { model.editing }, set: { model.editing = $0 })) { item in
                SubscriptionEditor(item, isNew: !model.subscriptions.contains { $0.id == item.id }).environment(model)
            }
    }

    /// False while the saved data is being read, and until the first questions are answered.
    private var isReady: Bool { model.isLoaded && !model.needsOnboarding }

    @ViewBuilder private var first: some View {
        ZStack {
            Ink.window.ignoresSafeArea()
            if model.isLoaded { OnboardingView() } else { ProgressView().controlSize(.small) }
        }
    }

    private var main: some View {
        NavigationSplitView {
            // The width goes last. Anything after it keeps the split view from seeing it.
            Sidebar().toolbar(removing: isReady ? nil : .sidebarToggle).navigationSplitViewColumnWidth(min: 190, ideal: 208, max: 250)
        } detail: {
            VStack(spacing: 0) {
                if let problem = model.storageProblem { Banner(symbol: "externaldrive.badge.exclamationmark", text: problem) }
                ZStack {
                    // Waits for its turn, so its first animations are seen.
                    if isReady { screen.id(model.screen).transition(still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.smooth(duration: 0.35), value: model.screen)
            }
            .background(Ink.window).background { CalmWindow().accessibilityHidden(true).allowsHitTesting(false) }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .overview: OverviewView()
        case .usage: UsageView()
        case .subscriptions: SubscriptionsView()
        case .alternatives: AlternativesView()
        case .market: MarketView()
        case .settings: SettingsView()
        }
    }
}

/// Keeps moving pages from upsetting the window they are in.
///
/// AppKit asked for a page's smallest, ideal and largest size whenever something on it moved, and that took longer than
/// drawing it. The window sets its own limits, so a page has none to give.
///
/// It also ends the app when a window needs more layout passes in a row than it has views. SwiftUI draws a page with a
/// few dozen views, and on macOS 15 opening a screen while the last one was still moving could take that many passes.
/// Empty views raise the limit and cost nothing.
private struct CalmWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Ballast() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Ballast: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            if subviews.isEmpty { for _ in 0..<400 { addSubview(NSView()) } }
            var next = superview
            while let view = next {
                if let page = view as? any SizedPage { page.sizingOptions = []; return }
                next = view.superview
            }
        }
    }
}
@MainActor private protocol SizedPage: NSView { var sizingOptions: NSHostingSizingOptions { get set } }
extension NSHostingView: SizedPage {}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List(selection: Binding<Screen?>(get: { model.screen }, set: { if let screen = $0 { model.screen = screen } })) {
            ForEach(Screen.allCases) { item in
                Label(item.title, systemImage: item.symbol).badge(item == .market ? recent : 0).tag(item)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { VStack(alignment: .leading, spacing: Gap.m) { AlertsButton(); status }.padding(Gap.m) }
        // The list with its foot would otherwise ask for more height than a small window has, and the foot is cut off.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
    /// Changes found in the last week.
    private var recent: Int { model.catalog.events.filter { $0.kind != .news && $0.detectedAt > Date().addingTimeInterval(-7 * 86_400) }.count }

    @ViewBuilder private var status: some View {
        if model.isDemo {
            VStack(alignment: .leading, spacing: Gap.s) {
                Text("Sample data").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text)
                Text("None of this is yours, and nothing is saved.").font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Use my own data") { model.exitDemo() }.buttonStyle(QuietButtonStyle(tint: Ink.blue))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(Gap.m).background(Ink.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            HStack(spacing: 6) {
                if model.busy.isEmpty { Circle().fill(!failing.isEmpty ? Ink.amber : lastSync == nil ? Ink.tertiary : Ink.mint).frame(width: 6, height: 6) } else { ProgressView().controlSize(.mini) }
                Text(model.busy.isEmpty ? summary : "Syncing").font(.small).foregroundStyle(Ink.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }
            .contentTransition(.opacity)
        }
    }
    private var failing: [Connection] { Connection.allCases.filter { model.connections[$0]?.state == .failed } }
    private var lastSync: Date? { model.connections.values.compactMap(\.lastSuccess).max() }
    private var summary: String {
        if let first = failing.first { return "\(first.title) needs attention" }
        guard let last = lastSync else { return "Nothing connected yet" }
        return "Synced \(When.ago(last))"
    }
}

private struct Banner: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(spacing: Gap.s) {
            Image(systemName: symbol).foregroundStyle(Ink.amber)
            Text(text).font(.note).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, Gap.xl).padding(.vertical, 10).background(Ink.amber.opacity(0.14))
    }
}

/// A short confirmation that leaves by itself. Problems stay longer.
private struct NoticeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            if let notice = model.notice {
                HStack(spacing: Gap.s) {
                    Image(systemName: notice.tone == .success ? "checkmark.circle.fill" : notice.tone == .problem ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .foregroundStyle(notice.tone == .success ? Ink.mint : notice.tone == .problem ? Ink.amber : Ink.blue).symbolEffect(.bounce, value: notice.id)
                    Text(notice.text).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.text).lineLimit(3)
                    Button { withAnimation(.snappy) { model.notice = nil } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.bareIcon).foregroundStyle(Ink.tertiary).accessibilityLabel("Dismiss")
                }
                .padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: 560).fixedSize(horizontal: true, vertical: false).floatingGlass(radius: 22)
                .id(notice.id)
                .transition(still ? .opacity : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .scale(scale: 0.94).combined(with: .opacity)))
                .task(id: notice.id) {
                    try? await Task.sleep(for: .seconds(notice.tone == .problem ? 9 : 4))
                    guard !Task.isCancelled, model.notice?.id == notice.id else { return }
                    withAnimation(.snappy) { model.notice = nil }
                }
            }
        }
    }
}
