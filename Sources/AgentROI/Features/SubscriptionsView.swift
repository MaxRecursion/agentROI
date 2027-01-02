import AgentROICore
import Charts
import SwiftUI

struct SubscriptionsView: View {
    @Environment(AppModel.self) private var model
    @State private var addsBill = false
    @State private var isTargeted = false

    var body: some View {
        ScreenScaffold("Subscriptions", subtitle: "What you pay, when it renews and how much of it you use") {
            Button { model.chooseCSV() } label: { Label("Import usage CSV", systemImage: "square.and.arrow.down") }.buttonStyle(QuietButtonStyle())
            Button("Add subscription") { model.editing = .draft(.other, fromPool: false) }.buttonStyle(PrimaryButtonStyle())
        } content: {
            if let dashboard = model.dashboard {
                totals(dashboard)
                plans(dashboard)
                HStack(alignment: .top, spacing: Gap.xl) {
                    SpendHistory(history: dashboard.spend.history).frame(maxWidth: .infinity, alignment: .topLeading)
                    Renewals(renewals: dashboard.spend.renewals).frame(width: 340, alignment: .topLeading)
                }
                Bills(addsBill: $addsBill)
                ConnectionList()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.pathExtension.lowercased() == "csv" }
            guard !files.isEmpty else { model.show("Drop a CSV exported from Cursor or GitHub.", .problem); return false }
            return files.map { model.importCSV(at: $0) }.contains(true)
        } isTargeted: { isTargeted = $0 }
        .overlay { if isTargeted { dropHint } }
        .animation(.settle, value: isTargeted)
        .sheet(isPresented: $addsBill) { BillEditor() }
    }

    private func totals(_ dashboard: Dashboard) -> some View {
        HStack(alignment: .top, spacing: Gap.l) {
            Stat(label: "You pay a month", value: INRFormat.string(dashboard.spend.monthly), note: dashboard.spend.unpriced.isEmpty ? nil : "Leaves out \(Phrase.list(dashboard.spend.unpriced.map(\.name))), which has no price in rupees", size: 34)
            Stat(label: "A year", value: INRFormat.string(dashboard.spend.annual), size: 34)
            Stat(label: "This month, expected", value: INRFormat.string(dashboard.spend.forecast), note: dashboard.spend.additionalThisMonth.flatMap { $0 > 0 ? "Includes \(INRFormat.string($0)) of extra charges so far" : nil } ?? "No extra charges recorded", size: 34)
            if dashboard.spend.employerMonthly > 0 { Stat(label: "Paid by your employer", value: INRFormat.string(dashboard.spend.employerMonthly), note: "Not part of your total", size: 34) }
        }
    }

    @ViewBuilder private func plans(_ dashboard: Dashboard) -> some View {
        if model.subscriptions.isEmpty {
            EmptyNote(symbol: "creditcard", title: "No subscriptions yet", text: "Add what you pay for and its price. Everything else builds on that.", action: ("Add subscription", { model.editing = .draft(.anthropic, fromPool: false) }))
        } else {
            VStack(spacing: 0) {
                let ordered = model.subscriptions.sorted { ($0.isPlaceholder ? 1 : 0, $0.isActive ? 0 : 1, -monthly($0)) < ($1.isPlaceholder ? 1 : 0, $1.isActive ? 0 : 1, -monthly($1)) }
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Hairline() }
                    if item.isPlaceholder { UnassignedRow(item: item) } else { SubscriptionRow(item: item, dashboard: dashboard) }
                }
            }
            .panel(padding: 6)
        }
    }
    private func monthly(_ item: Subscription) -> Decimal { model.cost.monthly(item)?.total ?? 0 }

    private var dropHint: some View {
        ZStack {
            Ink.window.opacity(0.7)
            VStack(spacing: Gap.s) {
                Image(systemName: "arrow.down.doc").font(.system(size: 30, weight: .light)).foregroundStyle(Ink.blue).symbolEffect(.bounce, value: isTargeted)
                Text("Drop to import usage").font(.sectionTitle).foregroundStyle(Ink.text)
                Text("Rows you already have are skipped").font(.note).foregroundStyle(Ink.secondary)
            }
            .padding(Gap.xl).floatingGlass()
        }
        .allowsHitTesting(false).transition(.opacity)
    }
}

extension Subscription {
    static func draft(_ provider: ProviderID, fromPool: Bool, price: Decimal = 0) -> Subscription { Subscription(provider: provider, name: "", price: .inr(price), fromPool: fromPool) }
}

private struct UnassignedRow: View {
    @Environment(AppModel.self) private var model
    var item: Subscription
    var body: some View {
        HStack(spacing: Gap.m) {
            ProviderMark(provider: model.descriptor(.other), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Not assigned yet").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                Text("Part of your combined amount. Assign it to see which plans earn their price.").font(.note).foregroundStyle(Ink.secondary)
            }
            Spacer()
            Text(INRFormat.string(item.price.amount)).font(.figure(17)).foregroundStyle(Ink.text).contentTransition(.numericText())
            Button("Assign") { model.editing = .draft(.anthropic, fromPool: true, price: item.price.amount) }.buttonStyle(QuietButtonStyle(tint: Ink.blue))
            Button("Change amount") { model.editing = item }.buttonStyle(QuietButtonStyle())
        }
        .padding(Gap.m)
    }
}

private struct SubscriptionRow: View {
    @Environment(AppModel.self) private var model
    var item: Subscription
    var dashboard: Dashboard
    @State private var isOpen = false
    @State private var isOver = false

    var body: some View {
        let insight = dashboard.report.insights.first { $0.id == item.id }, cost = model.cost.monthly(item)
        VStack(alignment: .leading, spacing: Gap.m) {
            Button { withAnimation(.settle) { isOpen.toggle() } } label: {
                HStack(spacing: Gap.m) {
                    ProviderMark(provider: model.descriptor(item.provider), size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                            if item.sponsor == .employer { Tag(text: "Employer pays", symbol: "building.2") }
                            if !item.isActive { Tag(text: "Cancelled", symbol: "xmark") }
                            if insight?.isUnderused == true { Tag(text: "Underused", symbol: "moon.zzz", color: Ink.amber) }
                        }
                        Text(subtitle).font(.note).foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: Gap.m)
                    if item.isActive {
                        VStack(alignment: .trailing, spacing: 5) {
                            Text(insight?.usage ?? "Use unknown").font(.figure(12, .medium)).foregroundStyle(insight?.utilisation == nil ? Ink.tertiary : Ink.text)
                            Meter(share: insight?.utilisation, color: model.descriptor(item.provider).color, height: 5).frame(width: 110)
                        }
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(cost.map { INRFormat.string($0.total) } ?? "No rate").font(.figure(17)).foregroundStyle(item.isActive ? Ink.text : Ink.tertiary)
                        Text("a month").font(.small).foregroundStyle(Ink.tertiary)
                    }
                    .frame(width: 90, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.bare)
            .accessibilityHint(isOpen ? "Hides the details" : "Shows cost, usage and billing details")
            if isOpen { details(insight, cost).transition(.opacity.combined(with: .offset(y: -6))) }
        }
        .padding(Gap.m)
        .background(Ink.text.opacity(isOver && !isOpen ? 0.035 : 0), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onHover { isOver = $0 }
        .contextMenu {
            Button("Edit…") { model.editing = item }
            Button(item.isActive ? "Mark as cancelled" : "Mark as active") { var copy = item; copy.isActive.toggle(); if let problem = model.upsert(copy) { model.show(problem, .problem) } }
        }
    }

    private var subtitle: String {
        var parts = [item.price.formatted + (item.cycle == .annual ? " a year" : " a month")]
        if item.tax == .exclusive { parts.append("plus tax") }
        if let renewal = dashboard.spend.renewals.first(where: { $0.id == item.id }) { parts.append("renews \(When.day(renewal.date))") }
        if item.planID == nil { parts.append("plan not identified") }
        return parts.joined(separator: ", ")
    }

    private func details(_ insight: SubscriptionInsight?, _ cost: CostBreakdown?) -> some View {
        let usage = dashboard.byProvider[item.provider], provider = model.descriptor(item.provider)
        return VStack(alignment: .leading, spacing: Gap.m) {
            HStack(alignment: .top, spacing: Gap.xl) {
                FactColumn(title: "Cost", facts: [
                    ("Price", cost.map { INRFormat.string($0.base, fraction: 2) }),
                    ("Tax", cost.map { item.tax == .inclusive ? "Included" : INRFormat.string($0.tax, fraction: 2) + ($0.taxAssumed ? ", assumed" : "") }),
                    ("Card's foreign fee", cost.map { item.price.currency == .inr ? "None" : INRFormat.string($0.foreignFee, fraction: 2) }),
                    ("Worth of unused limits", insight?.unusedValue.map { "≈ " + INRFormat.string($0) }),
                ])
                FactColumn(title: "Use, 30 days", facts: [
                    ("Active days", insight?.activeDays.map { "\($0) of \(insight?.observedDays ?? 0) tracked" }),
                    ("Per active day", insight?.costPerActiveDay.map { INRFormat.string($0) }),
                    ("Per session", insight?.costPerSession.map { INRFormat.string($0) }),
                    ("Tokens", usage.map { TokenFormat.string($0.month.total) }),
                ])
                FactColumn(title: "Extra charges", facts: extras(usage))
            }
            if let basis = insight?.basis, !basis.isEmpty { Text(basis).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: Gap.s) {
                Button("Edit") { model.editing = item }.buttonStyle(QuietButtonStyle())
                if let url = provider.usageURL { Link("Usage page", destination: url).buttonStyle(QuietButtonStyle()) }
                if let url = provider.pricingURL { Link("Pricing page", destination: url).buttonStyle(QuietButtonStyle()) }
                Spacer()
                SourceLine(id: item.provider)
            }
        }
        .padding(.leading, 44)
    }

    /// What was charged on top of the plan, from bills and from usage the provider marked as billed.
    private func extras(_ usage: UsageAnalytics?) -> [(String, String?)] {
        let month = LocalClock.india.monthInterval(containing: Date())
        let bills = model.invoices.filter { $0.provider == item.provider && month.contains($0.date) }.reduce(Decimal(0)) { $0 + (model.cost.monthly($1.additional, tax: .inclusive)?.total ?? 0) }
        var facts: [(String, String?)] = [("From bills this month", bills > 0 ? INRFormat.string(bills) : "None recorded")]
        if item.provider == .copilot { facts.append(("Billed by GitHub this month", dashboard.copilot?.billedUSD.map { USDFormat.string($0, fraction: 2) })) }
        if let billed = model.billedUsage(item.provider) { facts.append(("Usage billed, 30 days", USDFormat.string(billed, fraction: 2))) }
        return facts
    }
}

private struct FactColumn: View {
    var title: String
    var facts: [(String, String?)]
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text)
            ForEach(facts, id: \.0) { fact in
                HStack(alignment: .firstTextBaseline) {
                    Text(fact.0).font(.note).foregroundStyle(Ink.secondary)
                    Spacer(minLength: Gap.s)
                    Text(fact.1 ?? "Unknown").font(.figure(12, .medium)).foregroundStyle(fact.1 == nil ? Ink.tertiary : Ink.text)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct Renewals: View {
    @Environment(AppModel.self) private var model
    var renewals: [Renewal]
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Next renewals")
            if renewals.isEmpty { Text("Add a billing date to a subscription to get a reminder before it renews.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
            ForEach(renewals) { renewal in
                HStack(spacing: Gap.m) {
                    VStack(spacing: 0) {
                        Text(LocalClock.india.format(renewal.date, "d")).font(.figure(17)).foregroundStyle(Ink.text)
                        Text(LocalClock.india.format(renewal.date, "MMM")).font(.small).foregroundStyle(Ink.secondary)
                    }
                    .frame(width: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(renewal.subscription.name).font(.rowTitle).foregroundStyle(Ink.text)
                        Text(renewal.days == 0 ? "Today" : renewal.days == 1 ? "Tomorrow" : "In \(renewal.days) days").font(.small).foregroundStyle(renewal.days <= model.preferences.alerts.renewalLeadDays ? Ink.amber : Ink.secondary)
                    }
                    Spacer()
                    Text(renewal.amount.map { INRFormat.string($0) } ?? "–").font(.figure(13, .medium)).foregroundStyle(Ink.text)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct SpendHistory: View {
    var history: [MonthSpend]
    @State private var hovered: Date?
    var body: some View {
        let focus = hovered.flatMap { date in history.first { LocalClock.india.monthInterval(containing: date).start == $0.month } } ?? history.last
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Spending", focus.map(caption) ?? "Bills you add build this history")
            if let first = history.first, let last = history.last, history.count > 1 || last.invoiced != nil {
                let scale = AxisScale(upTo: history.compactMap { ($0.invoiced ?? $0.planned)?.double }.max() ?? 0)
                // Up to the end of the last month, or its label has no room and is dropped.
                let months = LocalClock.india.monthInterval(containing: first.month).start...LocalClock.india.monthInterval(containing: last.month).end
                Drawing { drawn in
                    Chart(history) { month in
                        if let paid = month.invoiced {
                            BarMark(x: .value("Month", month.month, unit: .month, calendar: LocalClock.india.calendar), y: .value("Rupees", paid.double * drawn), width: .fixed(22)).foregroundStyle(Ink.blue).cornerRadius(4)
                                .opacity(hovered == nil || focus?.id == month.id ? 1 : 0.4)
                        } else if let planned = month.planned {
                            // No bill recorded: an outline, so a plan is never mistaken for a payment.
                            BarMark(x: .value("Month", month.month, unit: .month, calendar: LocalClock.india.calendar), y: .value("Rupees", planned.double * drawn), width: .fixed(22)).foregroundStyle(Ink.blue.opacity(0.2)).cornerRadius(4)
                        }
                    }
                    .chartXSelection(value: $hovered)
                    .chartXScale(domain: months)
                    .chartYScale(domain: 0...scale.top)
                    .chartXAxis { AxisMarks(values: .stride(by: .month, calendar: LocalClock.india.calendar)) { value in AxisValueLabel(centered: true) { if let date = value.as(Date.self) { Text(LocalClock.india.format(date, "MMM")).font(.small).foregroundStyle(Ink.tertiary) } } } }
                    .chartYAxis { AxisMarks(position: .leading, values: scale.ticks) { value in AxisGridLine().foregroundStyle(Ink.hairline); AxisValueLabel { if let amount = value.as(Double.self) { Text(INRFormat.string(Decimal(amount).rounded(0))).font(.small).foregroundStyle(Ink.tertiary) } } } }
                    .frame(height: 170)
                }
                HStack(spacing: Gap.m) { ChartKey(color: Ink.blue, text: "Billed"); ChartKey(color: Ink.blue.opacity(0.25), text: "Plan prices, no bill added") }
            }
        }
    }
    private func caption(_ month: MonthSpend) -> String {
        let name = LocalClock.india.format(month.month, "MMMM yyyy")
        if let paid = month.invoiced { return "\(name): \(INRFormat.string(paid)) billed" }
        return "\(name): \(month.planned.map { INRFormat.string($0) } ?? "unknown") at plan prices"
    }
}

private struct Bills: View {
    @Environment(AppModel.self) private var model
    @Binding var addsBill: Bool
    @State private var showsAll = false
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Bills", "What you were actually charged, split into the plan and anything on top") {
                Button("Add a bill") { addsBill = true }.buttonStyle(QuietButtonStyle())
            }
            if model.invoices.isEmpty { Text("No bills yet. Cursor shows yours on its dashboard under Billing & Invoices.").font(.note).foregroundStyle(Ink.secondary) }
            VStack(spacing: 0) {
                let bills = showsAll ? model.invoices : Array(model.invoices.prefix(6))
                ForEach(Array(bills.enumerated()), id: \.element.id) { index, bill in
                    if index > 0 { Hairline() }
                    HStack(spacing: Gap.m) {
                        ProviderMark(provider: model.descriptor(bill.provider), size: 22)
                        Text(model.descriptor(bill.provider).name).font(.rowTitle).foregroundStyle(Ink.text).frame(width: 110, alignment: .leading)
                        Text(When.day(bill.date)).font(.note).foregroundStyle(Ink.secondary).frame(width: 90, alignment: .leading)
                        Text(bill.note).font(.note).foregroundStyle(Ink.secondary).lineLimit(1)
                        Spacer()
                        if bill.additional.amount > 0 { Text("+ \(bill.additional.formatted) extra").font(.figure(12, .medium)).foregroundStyle(Ink.amber) }
                        Text(bill.base.formatted).font(.figure(13, .medium)).foregroundStyle(Ink.text).frame(width: 84, alignment: .trailing)
                        Button { model.remove(bill) } label: { Image(systemName: "trash").font(.system(size: 11)) }.buttonStyle(.bareIcon).foregroundStyle(Ink.tertiary).help("Delete this bill").accessibilityLabel("Delete the \(model.descriptor(bill.provider).name) bill from \(When.day(bill.date))")
                    }
                    .padding(.vertical, 8)
                }
            }
            if model.invoices.count > 6 { Button(showsAll ? "Show fewer" : "Show all \(model.invoices.count)") { withAnimation(.settle) { showsAll.toggle() } }.buttonStyle(QuietButtonStyle()) }
        }
    }
}

// MARK: Editors

struct EditorFrame<Content: View>: View {
    var title: String
    var problem: String?
    var canSave = true
    var save: () -> Void
    var remove: (label: String, run: () -> Void)?
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text)
            content()
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.note).foregroundStyle(Ink.text).symbolRenderingMode(.multicolor).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if let remove { Button(remove.label, role: .destructive, action: remove.run).buttonStyle(QuietButtonStyle(tint: Ink.red)) }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save", action: save).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }
        .padding(Gap.l + 4).frame(width: 480).background(Ink.surface)
    }
}

struct FieldRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.m) {
            Text(label).font(.system(size: 13)).foregroundStyle(Ink.secondary).frame(width: 110, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SubscriptionEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Subscription
    @State private var amount: Decimal?
    @State private var hasDate: Bool
    @State private var problem: String?
    private let isNew: Bool

    init(_ item: Subscription, isNew: Bool) {
        _draft = State(initialValue: item); _amount = State(initialValue: item.price.amount == 0 ? nil : item.price.amount); _hasDate = State(initialValue: item.billingAnchor != nil)
        self.isNew = isNew
    }

    private var plans: [Plan] { model.catalog.plans.filter { $0.provider == draft.provider && !$0.isFree } }
    private var composed: Subscription {
        var item = draft
        item.price.amount = amount ?? 0
        if !hasDate { item.billingAnchor = nil }
        if item.name.trimmingCharacters(in: .whitespaces).isEmpty { item.name = model.catalog.plan(item.planID)?.name ?? model.descriptor(item.provider).name }
        return item
    }

    var body: some View {
        EditorFrame(title: draft.isPlaceholder ? "Unassigned amount" : isNew ? "Add a subscription" : "Edit \(draft.name)", problem: problem, canSave: (amount ?? 0) > 0 || (amount == 0 && !draft.isPlaceholder), save: save, remove: removal) {
            if draft.isPlaceholder {
                Text("This is the part of your combined amount that isn't linked to a plan yet. Changing it changes your total.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                FieldRow(label: "Amount a month") { amountField }
            } else {
                form
            }
        }
        .onChange(of: draft.provider) { draft.planID = nil }
        .onChange(of: draft.planID) { if let plan = model.catalog.plan(draft.planID) { draft.name = plan.name } }
    }

    private var removal: (label: String, run: () -> Void)? {
        guard !isNew else { return nil }
        return (draft.fromPool && !draft.isPlaceholder ? "Unassign" : "Delete", { model.remove(draft); dismiss() })
    }

    private func save() {
        problem = model.upsert(composed)
        if problem == nil { dismiss() }
    }

    private var amountField: some View {
        HStack(spacing: Gap.s) {
            AmountField("Amount", value: $amount).frame(width: 120)
            if !draft.isPlaceholder { SegmentBar(options: Currency.allCases.map { ($0, $0.symbol) }, selection: $draft.price.currency) }
        }
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            FieldRow(label: "Provider") {
                Picker("Provider", selection: $draft.provider) { ForEach(model.catalog.providers) { Text($0.product).tag($0.id) }; Text("Other").tag(ProviderID.other) }.labelsHidden().frame(maxWidth: 240, alignment: .leading)
            }
            if !plans.isEmpty {
                FieldRow(label: "Plan") {
                    Picker("Plan", selection: $draft.planID) { Text("Not sure").tag(String?.none); ForEach(plans) { Text($0.name).tag(String?.some($0.id)) } }.labelsHidden().frame(maxWidth: 240, alignment: .leading)
                }
            }
            FieldRow(label: "Name") { TextField("Name", text: $draft.name, prompt: Text(model.descriptor(draft.provider).name)).textFieldStyle(.roundedBorder).named("Name").frame(maxWidth: 240, alignment: .leading) }
            FieldRow(label: "You pay") { amountField }
            if let plan = model.catalog.plan(draft.planID), let price = plan.monthlyPrice, amount != price.money.amount || draft.price.currency != price.money.currency {
                FieldRow(label: "") { Button("Use the list price, \(price.money.formatted)") { amount = price.money.amount; draft.price.currency = price.money.currency; draft.tax = price.tax; draft.cycle = price.cycle }.buttonStyle(QuietButtonStyle(tint: Ink.blue)) }
            }
            FieldRow(label: "Billed") { SegmentBar(options: [(BillingCycle.monthly, "Monthly"), (.annual, "Yearly")], selection: $draft.cycle) }
            FieldRow(label: "Tax") { SegmentBar(options: [(TaxTreatment.inclusive, "Included"), (.exclusive, "Added on top"), (.unspecified, "Not sure")], selection: $draft.tax) }
            FieldRow(label: "Paid by") { SegmentBar(options: [(Sponsor.personal, "Me"), (.employer, "My employer")], selection: $draft.sponsor) }
            FieldRow(label: "Billing date") {
                HStack {
                    Toggle("Billing date", isOn: $hasDate).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    if hasDate { DatePicker("Billing date", selection: Binding(get: { draft.billingAnchor ?? Date() }, set: { draft.billingAnchor = $0 }), displayedComponents: .date).labelsHidden().environment(\.timeZone, LocalClock.india.timeZone) }
                    else { Text("Any past or coming charge. Needed for renewal reminders.").font(.small).foregroundStyle(Ink.tertiary) }
                }
            }
            if model.unassigned != nil || draft.fromPool {
                FieldRow(label: "Combined amount") {
                    HStack {
                        Toggle("Part of the combined amount", isOn: $draft.fromPool).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        Text(draft.fromPool ? "Taken out of the combined amount, so your total stays the same" : "Paid on top, so your total goes up").font(.small).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !isNew { FieldRow(label: "Status") { SegmentBar(options: [(true, "Active"), (false, "Cancelled")], selection: $draft.isActive) } }
            Hairline()
            HStack {
                Text("Costs you a month").font(.system(size: 13)).foregroundStyle(Ink.secondary)
                Spacer()
                Text(draft.sponsor == .employer ? "₹0, your employer pays" : model.cost.monthly(composed).map { INRFormat.string($0.total) } ?? "Needs an exchange rate").font(.figure(17)).foregroundStyle(Ink.text).contentTransition(.numericText())
            }
        }
        .onAppear { if hasDate && draft.billingAnchor == nil { draft.billingAnchor = Date() } }
        .onChange(of: hasDate) { if hasDate && draft.billingAnchor == nil { draft.billingAnchor = Date() } }
    }
}

private struct BillEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var provider: ProviderID = .cursor
    @State private var date = Date()
    @State private var base: Decimal?
    @State private var extra: Decimal?
    @State private var currency: Currency = .inr
    @State private var note = ""
    var body: some View {
        EditorFrame(title: "Add a bill", canSave: (base ?? 0) + (extra ?? 0) > 0, save: save) {
            VStack(alignment: .leading, spacing: Gap.m) {
                FieldRow(label: "Provider") { Picker("Provider", selection: $provider) { ForEach(model.catalog.providers) { Text($0.name).tag($0.id) } }.labelsHidden().frame(maxWidth: 240, alignment: .leading) }
                FieldRow(label: "Date") { DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden() }
                FieldRow(label: "Currency") { SegmentBar(options: Currency.allCases.map { ($0, $0.rawValue) }, selection: $currency) }
                HStack(spacing: Gap.l) {
                    NumberField("Plan, with tax", value: $base, prefix: currency.symbol, width: 150)
                    NumberField("Extra usage, with tax", value: $extra, prefix: currency.symbol, width: 150)
                }
                FieldRow(label: "Note") { TextField("Note", text: $note, prompt: Text("Optional")).textFieldStyle(.roundedBorder).named("Note") }
            }
        }
    }
    private func save() {
        model.add(Invoice(provider: provider, subscriptionID: model.subscriptions.first { $0.provider == provider }?.id, date: date, base: Money(base ?? 0, currency), additional: Money(extra ?? 0, currency), note: note))
        dismiss()
    }
}
