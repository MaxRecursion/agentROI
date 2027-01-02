import AgentROICore
import Charts
import SwiftUI

struct MarketView: View {
    @Environment(AppModel.self) private var model
    @State private var provider: ProviderID?
    @State private var adds: Adding?
    enum Adding: String, Identifiable { case provider, source; var id: String { rawValue } }

    var body: some View {
        ScreenScaffold("Market Watch", subtitle: lastCheck) {
            Button("Add provider") { adds = .provider }.buttonStyle(QuietButtonStyle())
            Button { model.checkMarketNow() } label: {
                HStack(spacing: 6) { if model.busy.contains(.market) { ProgressView().controlSize(.mini) }; Text(model.busy.contains(.market) ? "Checking" : "Check now") }
            }
            .buttonStyle(PrimaryButtonStyle()).disabled(model.busy.contains(.market) || model.isDemo)
        } content: {
            saving
            Findings(provider: $provider)
            Sources(adds: $adds)
        }
        .sheet(item: $adds) { kind in if kind == .provider { ProviderEditor() } else { SourceEditor() } }
    }

    private var lastCheck: String {
        if model.isDemo { return "Sample data uses the prices bundled with the app, read \(When.day(SeedCatalog.verifiedAt))." }
        guard let last = model.catalog.lastFullCheck else { return "Prices bundled with the app were read \(When.day(SeedCatalog.verifiedAt)). Check now to read today's." }
        return "Official pages last checked \(When.ago(last)). Checks run once a week, and after your Mac wakes if one was missed."
    }

    @ViewBuilder private var saving: some View {
        if let dashboard = model.dashboard, let id = dashboard.report.headline.planID, let plan = dashboard.report.evaluation(id), let saving = plan.savings, saving.monthly > 0 {
            HStack(alignment: .firstTextBaseline, spacing: Gap.s) {
                Text(INRFormat.string(saving.monthly)).font(.figure(28)).foregroundStyle(Ink.mint)
                Text("a month is the most you could save today, with \(plan.plan.name)\(plan.verdict.isProven ? "." : ", if a trial shows it's enough.")").font(.system(size: 14)).foregroundStyle(Ink.text)
                Spacer()
                Button("See why") { model.selectedPlanID = id; model.screen = .alternatives }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

/// The news gets most of a small window.
private struct Findings: View {
    @Environment(\.contentWidth) private var width
    @Binding var provider: ProviderID?
    var body: some View {
        HStack(alignment: .top, spacing: Gap.xl) {
            Discoveries(provider: $provider).frame(maxWidth: .infinity, alignment: .topLeading)
            PriceHistory().frame(width: width < 860 ? 320 : 400, alignment: .topLeading)
        }
    }
}

private struct Discoveries: View {
    @Environment(AppModel.self) private var model
    @Binding var provider: ProviderID?
    @State private var count = 12
    var body: some View {
        let events = model.catalog.events.filter { provider == nil || $0.provider == provider }.sorted { $0.date > $1.date }, providers = Set(model.catalog.events.map(\.provider))
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("What changed", "Read from official pages and release feeds") {
                if providers.count > 1 {
                    Picker("Provider", selection: $provider) { Text("All providers").tag(ProviderID?.none); ForEach(model.catalog.providers.filter { providers.contains($0.id) }) { Text($0.name).tag(ProviderID?.some($0.id)) } }.labelsHidden().frame(width: 150, alignment: .leading)
                }
            }
            if events.isEmpty { EmptyNote(symbol: "binoculars", title: "Nothing new yet", text: "Price changes, new plans, new models and limit changes appear here after a check finds them.") }
            VStack(spacing: 0) {
                ForEach(Array(events.prefix(count).enumerated()), id: \.element.id) { index, event in
                    if index > 0 { Hairline() }
                    EventRow(event: event)
                }
            }
            if events.count > count { Button("Show more") { withAnimation(.settle) { count += 12 } }.buttonStyle(QuietButtonStyle()) }
        }
    }
}

extension MarketEvent.Kind {
    var symbol: String {
        switch self {
        case .priceDrop: "arrow.down.right"
        case .priceRise: "arrow.up.right"
        case .newPlan: "plus.rectangle.on.rectangle"
        case .planMissing: "rectangle.slash"
        case .allowanceChange: "gauge.with.dots.needle.50percent"
        case .newModel: "cpu"
        case .modelPriceChange: "tag"
        case .news: "newspaper"
        case .needsReview: "exclamationmark.magnifyingglass"
        }
    }
    var color: Color {
        switch self { case .priceDrop: Ink.mint; case .priceRise, .planMissing, .needsReview: Ink.amber; case .newPlan, .newModel, .allowanceChange, .modelPriceChange: Ink.blue; case .news: Ink.secondary }
    }
}

private struct EventRow: View {
    @Environment(AppModel.self) private var model
    var event: MarketEvent
    var body: some View {
        HStack(alignment: .top, spacing: Gap.m) {
            Image(systemName: event.kind.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(event.kind.color).frame(width: 30, height: 30).background(event.kind.color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text([event.kind.title, model.descriptor(event.provider).name, When.day(event.date)].joined(separator: "  ·  ")).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Text(event.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
                if !event.detail.isEmpty { Text(event.detail).font(.note).foregroundStyle(Ink.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Gap.s)
            if let url = event.url { Link(destination: url) { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)) }.buttonStyle(QuietButtonStyle(tint: Ink.blue)).help("Open the source: \(url.absoluteString)").accessibilityLabel("Open the source") }
        }
        .padding(.vertical, Gap.m)
    }
}

/// Every price this Mac has recorded for a plan, with where it was read.
private struct PriceHistory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.contentWidth) private var width
    @State private var planID: String?
    private var plans: [Plan] { model.catalog.plans.filter { plan in !plan.isFree && model.catalog.history.contains { $0.planID == plan.id } } }
    var body: some View {
        let id = [planID, model.selectedPlanID].compactMap { $0 }.first { id in plans.contains { $0.id == id } } ?? plans.first?.id
        let records = model.catalog.history.filter { $0.planID == id }.sorted { $0.observedAt < $1.observedAt }
        let main = records.last.map { last in records.filter { $0.price.money.currency == last.price.money.currency && $0.price.cycle == last.price.cycle } } ?? []
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Price history") {
                Picker("Plan", selection: Binding(get: { id }, set: { planID = $0 })) { ForEach(plans) { Text($0.name).tag(String?.some($0.id)) } }.labelsHidden().frame(width: width < 860 ? 140 : 180, alignment: .trailing)
            }
            if main.count > 1 {
                Drawing(animation: .easeOut(duration: 0.8)) { drawn in
                    Chart {
                        ForEach(main) { record in
                            LineMark(x: .value("Date", record.observedAt), y: .value("Price", record.price.money.amount.double)).interpolationMethod(.stepEnd).foregroundStyle(Ink.blue).lineStyle(StrokeStyle(lineWidth: 2))
                            PointMark(x: .value("Date", record.observedAt), y: .value("Price", record.price.money.amount.double)).foregroundStyle(Ink.blue).symbolSize(50)
                        }
                        if let last = main.last { LineMark(x: .value("Date", Date()), y: .value("Price", last.price.money.amount.double)).interpolationMethod(.stepEnd).foregroundStyle(Ink.blue) }
                    }
                    .chartYScale(domain: .automatic(includesZero: true))
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { value in AxisValueLabel { if let date = value.as(Date.self) { Text(LocalClock.india.format(date, "d MMM")).font(.small).foregroundStyle(Ink.tertiary) } } } }
                    .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in AxisGridLine().foregroundStyle(Ink.hairline); AxisValueLabel { if let amount = value.as(Double.self) { Text("\(main[0].price.money.currency.symbol)\(Int(amount))").font(.small).foregroundStyle(Ink.tertiary) } } } }
                    .frame(height: 130).mask { Rectangle().scaleEffect(x: drawn, anchor: .leading) }
                }
            } else { Text("One price recorded so far. A chart appears after it changes.").font(.note).foregroundStyle(Ink.secondary) }
            ForEach(records.reversed().prefix(6)) { record in
                HStack(spacing: Gap.s) {
                    Text(When.day(record.observedAt)).font(.note).foregroundStyle(Ink.secondary).frame(width: 76, alignment: .leading)
                    Text(record.price.money.formatted + (record.price.cycle == .annual ? " a year" : " a month")).font(.figure(13, .medium)).foregroundStyle(Ink.text).fixedSize()
                    Spacer()
                    Text(method(record.method)).font(.small).foregroundStyle(Ink.tertiary)
                    if let url = record.source { Link(destination: url) { Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold)) }.foregroundStyle(Ink.blue).help(url.absoluteString).accessibilityLabel("Open the source") }
                }
            }
        }
        .panel()
    }
    private func method(_ method: PriceRecord.Method) -> String { switch method { case .bundled: "built in"; case .live: "read live"; case .manual: "entered by you" } }
}

private struct Sources: View {
    @Environment(AppModel.self) private var model
    @Binding var adds: MarketView.Adding?
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Where prices come from", "If a page can't be read, its last verified values stay and it's marked here") {
                Button("Watch another page") { adds = .source }.buttonStyle(QuietButtonStyle())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Gap.xl, alignment: .top), count: 2), alignment: .leading, spacing: Gap.m) {
                ForEach(model.catalog.sources) { source in row(source) }
            }
        }
    }
    private func row(_ source: PricingSource) -> some View {
        let status = model.catalog.status[source.id] ?? SourceStatus()
        let (symbol, color): (String, Color) = switch status.health { case .ok: ("checkmark.circle.fill", Ink.mint); case .failed, .layoutChanged: ("exclamationmark.triangle.fill", Ink.amber); case .never: ("circle.dashed", Ink.tertiary) }
        return HStack(alignment: .top, spacing: Gap.s) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(color).padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Link(source.title, destination: source.url).font(.rowTitle).foregroundStyle(Ink.text).help(source.url.absoluteString)
                Text(detail(status, source)).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if source.isCustom { Button { model.removeSource(source) } label: { Image(systemName: "xmark").font(.system(size: 10)) }.buttonStyle(.bareIcon).foregroundStyle(Ink.tertiary).help("Stop watching this page").accessibilityLabel("Stop watching this page") }
        }
        .contextMenu { if source.isCustom { Button("Stop watching") { model.removeSource(source) } } }
    }
    private func detail(_ status: SourceStatus, _ source: PricingSource) -> String {
        switch status.health {
        case .ok: "Checked \(When.ago(status.lastSuccess))"
        case .never: source.isCustom ? "Not checked yet" : "Bundled values from \(When.day(SeedCatalog.verifiedAt))"
        case .failed: "\(status.message ?? "Couldn't be reached"). Last good check \(When.ago(status.lastSuccess))."
        case .layoutChanged: "The page changed shape, so nothing was read from it. Last good check \(When.ago(status.lastSuccess))."
        }
    }
}

private struct SourceEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var address = ""
    @State private var provider: ProviderID = .other
    private var url: URL? { AddressRule.url(address) }
    var body: some View {
        EditorFrame(title: "Watch a page", problem: address.isEmpty || url != nil ? nil : "Enter a full address that starts with https://", canSave: url != nil && !title.isEmpty, save: { if let url { model.addSource(title: title, url: url, provider: provider) }; dismiss() }) {
            VStack(alignment: .leading, spacing: Gap.m) {
                Text("You'll be told when a price on the page changes. Agent ROI won't guess what the new price means, so you confirm it yourself.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                FieldRow(label: "Name") { TextField("Name", text: $title, prompt: Text("Example pricing")).textFieldStyle(.roundedBorder).named("Name") }
                FieldRow(label: "Address") { TextField("Address", text: $address, prompt: Text("https://")).textFieldStyle(.roundedBorder).named("Address") }
                FieldRow(label: "Provider") { Picker("Provider", selection: $provider) { ForEach(model.catalog.providers) { Text($0.name).tag($0.id) }; Text("Other").tag(ProviderID.other) }.labelsHidden().frame(maxWidth: 220, alignment: .leading) }
            }
        }
    }
}

enum AddressRule {
    /// Only secure web addresses with a real host can be watched.
    static func url(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https", let host = url.host(), host.contains(".") else { return nil }
        return url
    }
}

/// A provider the app doesn't know yet. Once added it is compared like any other.
private struct ProviderEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var plan = ""
    @State private var address = ""
    @State private var price: Decimal?
    @State private var currency: Currency = .usd
    @State private var includesTax = false
    @State private var features: Set<Capability> = []
    private var url: URL? { AddressRule.url(address) }
    private var identifier: ProviderID { ProviderID(rawValue: "custom-" + StableHash.hex(name.lowercased())) }
    private var exists: Bool { model.catalog.providers.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    var body: some View {
        EditorFrame(title: "Add a provider", problem: exists ? "\(name) is already in the list." : !address.isEmpty && url == nil ? "Enter a full address that starts with https://" : nil, canSave: !name.isEmpty && !exists && (address.isEmpty || url != nil), save: save) {
            VStack(alignment: .leading, spacing: Gap.m) {
                FieldRow(label: "Provider") { TextField("Provider", text: $name, prompt: Text("Name")).textFieldStyle(.roundedBorder).named("Provider") }
                FieldRow(label: "Plan") { TextField("Plan", text: $plan, prompt: Text("Pro")).textFieldStyle(.roundedBorder).named("Plan") }
                HStack(alignment: .bottom, spacing: Gap.m) {
                    NumberField("Price a month", value: $price, prefix: currency.symbol)
                    SegmentBar(options: Currency.allCases.map { ($0, $0.symbol) }, selection: $currency).padding(.bottom, 2)
                    SegmentBar(options: [(false, "Plus tax"), (true, "Tax included")], selection: $includesTax).padding(.bottom, 2)
                }
                FieldRow(label: "Pricing page") { TextField("Pricing page", text: $address, prompt: Text("https://, watched for changes")).textFieldStyle(.roundedBorder).named("Pricing page") }
                Text("What it can do").font(.note).foregroundStyle(Ink.secondary)
                FlowRow(spacing: 6) {
                    ForEach(Capability.allCases) { item in
                        let isOn = features.contains(item)
                        Button { if isOn { features.remove(item) } else { features.insert(item) } } label: { Label(item.title, systemImage: isOn ? "checkmark" : "plus").font(.small) }
                            .buttonStyle(QuietButtonStyle(tint: isOn ? Ink.blue : Ink.secondary)).accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                Text("Anything left off counts as not confirmed, not as missing.").font(.small).foregroundStyle(Ink.tertiary)
            }
        }
    }
    private func save() {
        let descriptor = ProviderDescriptor(id: identifier, name: name, product: name, accentHex: 0x8D97A8, lightHex: 0x667080, symbol: "app.dashed", pricingURL: url, isCustom: true)
        let entry = price.map { amount in
            Plan(id: identifier.rawValue + ".plan", provider: identifier, name: plan.isEmpty ? name : "\(name) \(plan)", prices: [ListPrice(Money(amount, currency), tax: includesTax ? .inclusive : .exclusive)],
                 allowance: .unknown, allowanceNote: "You added this plan, and its limits haven't been entered.", capabilities: Dictionary(uniqueKeysWithValues: features.map { ($0, CapabilityFact(.yes, "Entered by you")) }),
                 caveats: [], sources: url.map { [SourceRef(title: "\(name) pricing", url: $0)] } ?? [], verifiedAt: Date(), verification: .userEntered)
        }
        model.add(descriptor, plan: entry, watch: url)
        dismiss()
    }
}
