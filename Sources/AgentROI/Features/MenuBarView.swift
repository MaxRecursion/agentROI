import AgentROICore
import AppKit
import SwiftUI

/// What you want to know between two prompts: how much room is left, and when it comes back.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            header.reveal(shown, 0)
            limits.reveal(shown, 1)
            Hairline()
            usage.reveal(shown, 2)
            Hairline()
            money.reveal(shown, 3)
            footer.reveal(shown, 4)
        }
        .padding(Gap.l).frame(width: 340)
        .onAppear { withAnimation(still ? nil : .settle) { shown = true }; Task { await model.sync(.claudeLimits) } }
        .onDisappear { shown = false }
    }

    private var header: some View {
        HStack {
            Text("Agent ROI").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
            if model.isDemo { Tag(text: "Sample data", symbol: nil, color: Ink.blue) }
            Spacer()
            Button { model.syncEverything() } label: { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .medium)).symbolEffect(.rotate, options: .repeat(.continuous), isActive: !model.busy.isEmpty && !still) }
                .buttonStyle(.bare).foregroundStyle(Ink.secondary).help("Sync now").accessibilityLabel("Sync now").disabled(model.isDemo)
        }
    }

    private var limits: some View {
        HStack(alignment: .top, spacing: Gap.xl) {
            LimitRing(provider: .anthropic, window: .fiveHour, size: 104).frame(maxWidth: .infinity)
            LimitRing(provider: .anthropic, window: .weekly, size: 104).frame(maxWidth: .infinity)
        }
    }

    private var usage: some View {
        VStack(spacing: Gap.m) {
            line(.anthropic, "Claude today", today(.anthropic), nil)
            line(.copilot, "Copilot credits", credits, model.dashboard?.copilot?.share)
            line(.cursor, "Cursor, 30 days", month(.cursor), nil)
            if model.preferences.codexEnabled || model.dashboard?.byProvider[.openAI] != nil { line(.openAI, "Codex weekly limit", codex, model.quota(.openAI, .weekly).percent.map { $0 / 100 }) }
        }
    }
    private func line(_ id: ProviderID, _ title: String, _ value: String, _ share: Double?) -> some View {
        let provider = model.descriptor(id)
        return VStack(spacing: 5) {
            HStack(spacing: Gap.s) {
                ProviderMark(provider: provider, size: 20)
                Text(title).font(.system(size: 12.5)).foregroundStyle(Ink.text)
                Spacer()
                Text(value).font(.figure(12.5, .medium)).foregroundStyle(Ink.text).contentTransition(.numericText())
            }
            if let share { Meter(share: share, color: levelColor(share, base: provider.color), height: 4).padding(.leading, 28) }
        }
        .accessibilityElement(children: .combine)
    }
    private func today(_ id: ProviderID) -> String { model.dashboard?.byProvider[id].map { TokenFormat.string($0.today.total) + " tokens" } ?? "Not tracked" }
    private func month(_ id: ProviderID) -> String { model.dashboard?.byProvider[id].map { TokenFormat.string($0.month.total) + " tokens" } ?? "Not tracked" }
    private var codex: String { model.quota(.openAI, .weekly).percent.map { "\(Int($0.rounded()))%" } ?? "Unknown" }
    private var credits: String {
        guard let usage = model.dashboard?.copilot else { return "Not tracked" }
        return usage.remaining.map { "\(INRFormat.string($0.rounded(0), symbol: false)) left" } ?? "\(INRFormat.string(usage.used.rounded(0), symbol: false)) used"
    }

    private var money: some View {
        VStack(spacing: 9) {
            fact("You pay", model.dashboard.map { INRFormat.string($0.spend.monthly) + " a month" } ?? "–")
            if let next = model.dashboard?.spend.renewals.first { fact("Next renewal", "\(next.subscription.name), \(When.day(next.date))") }
            if let report = model.dashboard?.report { saving(report.headline, model.dashboard?.potentialSaving, plan: report.headline.planID.flatMap { report.evaluation($0)?.plan.name }) }
        }
    }
    /// A saving is green only when the plan behind it holds up against your own work.
    @ViewBuilder private func saving(_ headline: Headline, _ saving: Savings?, plan: String?) -> some View {
        if headline.answer == .noData { fact("Savings", "Needs some usage first") }
        else if let saving, headline.answer != .unproven { fact("You could save", INRFormat.string(saving.monthly) + " a month", Ink.mint) }
        else if let saving, let plan { fact("You could save", INRFormat.string(saving.monthly) + " a month", note: "if \(plan) passes a trial") }
        else { fact("Savings", headline.answer == .unproven ? "Not proven yet" : headline.title) }
    }
    private func fact(_ label: String, _ value: String, _ color: Color = Ink.text, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.system(size: 12.5)).foregroundStyle(Ink.secondary)
            Spacer(minLength: Gap.m)
            VStack(alignment: .trailing, spacing: 1) {
                Text(value).font(.figure(13)).foregroundStyle(color).multilineTextAlignment(.trailing).lineLimit(2)
                if let note { Text(note).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack {
            Button("Open Agent ROI") { open(.overview) }.buttonStyle(PrimaryButtonStyle())
            Spacer()
            Button { open(.settings) } label: { Image(systemName: "gearshape") }.buttonStyle(.bareIcon).foregroundStyle(Ink.secondary).help("Settings").accessibilityLabel("Settings")
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.buttonStyle(.bareIcon).foregroundStyle(Ink.secondary).help("Quit Agent ROI").accessibilityLabel("Quit Agent ROI").padding(.leading, Gap.s)
        }
    }
    private func open(_ screen: Screen) {
        dismiss()
        model.screen = screen
        openWindow(id: "main")
        NSApp.activate()
    }
}

private extension View {
    /// Rows settle in one after another as the popover opens.
    func reveal(_ shown: Bool, _ order: Int) -> some View {
        opacity(shown ? 1 : 0).offset(y: shown ? 0 : 10).animation(.settle.delay(Double(order) * 0.035), value: shown)
    }
}

/// A miniature of the merger, plus the tightest Claude limit when there is a live one.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let tightest = model.tightestClaudeLimit.map { Int($0.rounded()) }
        HStack(spacing: 4) {
            Image(nsImage: Self.glyph)
            if model.preferences.menuBarShowsLimit, let tightest { Text("\(tightest)%").monospacedDigit() }
        }
        .accessibilityLabel(tightest.map { "Agent ROI, Claude limit \($0) percent used" } ?? "Agent ROI")
        .onAppear { model.showWindow = { openWindow(id: "main"); NSApp.activate() } }
    }
    private static let glyph: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            NSColor.black.setStroke()
            // Three strands of different weight flowing into one.
            for (from, to, width) in [(3.0, 7.0, 2.2), (8.5, 8.5, 1.5), (13.0, 9.6, 1.0)] {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 1, y: from)); path.curve(to: NSPoint(x: 11, y: to), controlPoint1: NSPoint(x: 6, y: from), controlPoint2: NSPoint(x: 6, y: to)); path.line(to: NSPoint(x: 17, y: to))
                path.lineWidth = width; path.lineCapStyle = .round; path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
