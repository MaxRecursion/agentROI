import AgentROICore
import SwiftUI

/// First run: what you pay, how it splits, what may be read, and what a replacement must do.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var combined: Decimal? = 4_300
    @State private var cursor: Decimal? = 654
    @State private var budget: Decimal?
    @State private var parts: [Part] = [Part(provider: .anthropic), Part(provider: .openAI), Part(provider: .copilot), Part(provider: .google)]
    @State private var problem: String?

    struct Part: Identifiable {
        var id = UUID()
        var provider: ProviderID
        var planID: String?
        var amount: Decimal?
    }
    private var total: Decimal { (combined ?? 0) + (cursor ?? 0) }
    private var assigned: Decimal { parts.reduce(0) { $0 + ($1.amount ?? 0) } }

    var body: some View {
        VStack(spacing: 0) {
            OnboardingRibbons(amounts: ribbons).frame(height: 150).padding(.top, Gap.xl)
            ScrollView {
                VStack(alignment: .leading, spacing: Gap.l) {
                    Group {
                        switch step { case 0: spending; case 1: split; case 2: connect; default: needs }
                    }
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24))))
                }
                .frame(maxWidth: step < 2 ? 520 : 820, alignment: .leading).frame(maxWidth: .infinity).padding(Gap.xl)
            }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.window)
    }

    private var ribbons: [(color: Color, amount: Double)] {
        let named = parts.filter { ($0.amount ?? 0) > 0 }.map { (model.descriptor($0.provider).color, ($0.amount ?? 0).double) }
        let rest = max(0, (combined ?? 0) - assigned)
        return (named + (rest > 0 ? [(Ink.blue, rest.double)] : []) + ((cursor ?? 0) > 0 ? [(model.descriptor(.cursor).color, (cursor ?? 0).double)] : [])).map { (color: $0.0, amount: $0.1) }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .semibold)).foregroundStyle(Ink.text)
            Text(text).font(.system(size: 14)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var spending: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            heading("What do you pay for AI each month?", "Agent ROI compares this with every coding plan on sale, and tells you when one of them could replace the lot.")
            HStack(alignment: .top, spacing: Gap.l) {
                NumberField("AI subscriptions, combined", value: $combined, prefix: "₹", width: 190)
                NumberField("Cursor", value: $cursor, prefix: "₹", width: 130)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { RollingFigure(value: total.double).font(.figure(40)).foregroundStyle(Ink.text); Text("a month").font(.system(size: 14)).foregroundStyle(Ink.secondary) }
                    .animation(.settle, value: total)
                HStack(spacing: 4) { RollingFigure(value: (total * 12).double); Text("a year") }.font(.figure(14, .medium)).foregroundStyle(Ink.secondary).animation(.settle, value: total)
            }
            NumberField("Budget for a single replacement", value: Binding(get: { budget ?? total }, set: { budget = $0 }), prefix: "₹", width: 190)
        }
    }

    private var split: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            heading("Which subscriptions make up the \(INRFormat.string(combined ?? 0))?", "Enter what you know. Your total stays the same, and anything left over is kept as unassigned.")
            VStack(spacing: Gap.s) {
                ForEach($parts) { $part in
                    HStack(spacing: Gap.m) {
                        ProviderMark(provider: model.descriptor(part.provider), size: 28)
                        Picker("Provider", selection: $part.provider) { ForEach(model.catalog.providers.filter { $0.id != .cursor }) { Text($0.name).tag($0.id) } }.labelsHidden().frame(width: 120, alignment: .leading)
                            .onChange(of: part.provider) { part.planID = nil }
                        Picker("Plan", selection: $part.planID) { Text("Plan not sure").tag(String?.none); ForEach(model.catalog.plans.filter { $0.provider == part.provider && !$0.isFree }) { Text($0.name).tag(String?.some($0.id)) } }.labelsHidden().frame(width: 170, alignment: .leading)
                        Spacer(minLength: 0)
                        AmountField("Amount for \(model.descriptor(part.provider).name)", value: $part.amount, prefix: "₹").frame(width: 110)
                    }
                }
                Button { withAnimation(.settle) { parts.append(Part(provider: .google)) } } label: { Label("Add another", systemImage: "plus") }.buttonStyle(QuietButtonStyle()).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(assigned > (combined ?? 0) ? "Over the combined amount by" : "Left to assign").font(.system(size: 13)).foregroundStyle(Ink.secondary)
                RollingFigure(value: abs(((combined ?? 0) - assigned).double)).font(.figure(17)).foregroundStyle(assigned > (combined ?? 0) ? Ink.amber : Ink.text).animation(.settle, value: assigned)
            }
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            heading("Where should usage come from?", "Turn on only what you're comfortable with. You can change any of this later.")
            ConnectionList(showsHeader: false)
        }
    }
    private var needs: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            heading("What must a replacement do?", "A plan that lacks a must-have is never recommended.")
            MustHaves(showsHeader: false)
        }
    }

    private var footer: some View {
        HStack(spacing: Gap.m) {
            if step == 0 { Button("Explore with sample data first") { model.enterDemo() }.buttonStyle(QuietButtonStyle()) }
            else { Button("Back") { move(-1) }.buttonStyle(QuietButtonStyle()) }
            if let problem { Text(problem).font(.note).foregroundStyle(Ink.amber) }
            Spacer()
            HStack(spacing: 6) { ForEach(0..<4, id: \.self) { Capsule().fill($0 == step ? Ink.blue : Ink.text.opacity(0.16)).frame(width: $0 == step ? 20 : 6, height: 6) } }.animation(.touch, value: step).accessibilityLabel("Step \(step + 1) of 4")
            Spacer()
            Button(step == 3 ? "See the answer" : "Continue") { next() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, Gap.xl).padding(.vertical, Gap.l)
        .background(alignment: .top) { Hairline() }
    }

    private func move(_ by: Int) { problem = nil; withAnimation(.settle) { step += by } }
    private func next() {
        if step == 1 {
            do { try store() } catch { problem = error.localizedDescription; return }
        }
        if step == 3 { model.finishOnboarding() } else { move(1) }
    }
    private func store() throws {
        let members = parts.compactMap { part -> Subscription? in
            guard let amount = part.amount, amount != 0 else { return nil }
            return Subscription(id: part.id, provider: part.provider, name: model.catalog.plan(part.planID)?.name ?? model.descriptor(part.provider).name, planID: part.planID, price: .inr(amount), fromPool: true)
        }
        var items = try PoolAllocator.allocate(pool: combined ?? 0, to: members)
        if let cursor, cursor > 0 { items.append(Subscription(provider: .cursor, name: "Cursor", price: .inr(cursor))) }
        model.setSubscriptions(items)
        model.edit { $0.budget = budget ?? total }
    }
}

/// The signature in miniature: the amounts being typed flow together into one payment.
private struct OnboardingRibbons: View {
    var amounts: [(color: Color, amount: Double)]
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var drawn = false
    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in draw(&context, size) }
                .mask(alignment: .leading) { Rectangle().frame(width: drawn ? proxy.size.width : 0) }
        }
        .onAppear { withAnimation(still ? nil : .easeOut(duration: 1.3)) { drawn = true } }
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let total = max(1, amounts.reduce(0) { $0 + $1.amount }), thickness = 44.0
        let meet = size.width * 0.62, bend = meet * 0.55
        let lane = size.height / Double(max(1, amounts.count))
        var joined = (size.height - thickness) / 2
        for (index, item) in amounts.enumerated() {
            let height = max(2, item.amount / total * thickness), start = lane * (Double(index) + 0.5) - height / 2
            var path = Path(), rim = Path()
            path.move(to: CGPoint(x: 0, y: start))
            path.addCurve(to: CGPoint(x: meet, y: joined), control1: CGPoint(x: bend, y: start), control2: CGPoint(x: bend, y: joined))
            path.addLine(to: CGPoint(x: size.width, y: joined))
            path.addLine(to: CGPoint(x: size.width, y: joined + height))
            path.addLine(to: CGPoint(x: meet, y: joined + height))
            path.addCurve(to: CGPoint(x: 0, y: start + height), control1: CGPoint(x: bend, y: joined + height), control2: CGPoint(x: bend, y: start + height))
            path.closeSubpath()
            rim.move(to: CGPoint(x: 0, y: start))
            rim.addCurve(to: CGPoint(x: meet, y: joined), control1: CGPoint(x: bend, y: start), control2: CGPoint(x: bend, y: joined))
            let end = CGPoint(x: size.width, y: 0)
            context.fill(path, with: .linearGradient(Gradient(stops: [.init(color: item.color.opacity(0), location: 0), .init(color: item.color.opacity(0.85), location: 0.3), .init(color: item.color.opacity(0.95), location: 0.62), .init(color: item.color.opacity(0), location: 1)]), startPoint: .zero, endPoint: end))
            context.stroke(rim, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.35), location: 0.4), .init(color: .white.opacity(0), location: 0.62)]), startPoint: .zero, endPoint: end), lineWidth: 1)
            joined += height
        }
    }
}
