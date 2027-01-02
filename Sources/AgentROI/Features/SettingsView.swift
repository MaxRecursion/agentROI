import AgentROICore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsDeletion = false
    @State private var deletes: ProviderID?
    @State private var login = LoginItem.State.off
    @Environment(\.controlActiveState) private var activity

    var body: some View {
        ScreenScaffold("Settings", subtitle: model.isDemo ? "You're looking at sample data. Changes here aren't saved." : nil) {
            Button(model.isDemo ? "Leave sample data" : "Explore with sample data") { model.isDemo ? model.exitDemo() : model.enterDemo() }.buttonStyle(QuietButtonStyle())
        } content: {
            money
            MustHaves()
            ConnectionList()
            notifications
            general
            privacy
        }
        .task(id: activity) { login = await LoginItem.state(); await model.checkNotificationAccess() }
        .confirmationDialog("Delete everything Agent ROI has stored?", isPresented: $confirmsDeletion) {
            Button("Delete everything", role: .destructive) { Task { await model.deleteEverything() } }
        } message: { Text("Removes your subscriptions, bills, usage history, settings and GitHub token from this Mac, and takes the limit tracker out of Claude Code's settings. Claude Code's own files stay as they are. This can't be undone.") }
        .confirmationDialog("Delete \(deletes.map { model.descriptor($0).name } ?? "") usage?", isPresented: Binding(get: { deletes != nil }, set: { if !$0 { deletes = nil } }), presenting: deletes) { id in
            Button("Disconnect and delete", role: .destructive) { model.deleteUsage(id) }
        } message: { _ in Text("Turns the connection off and removes the usage and limits recorded here. Your subscriptions and bills stay.") }
    }

    private var money: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            SectionHeader("Budget and conversion", "Used to turn every price into what you'd really pay in rupees")
            HStack(alignment: .top, spacing: Gap.l) {
                NumberField("Budget a month", value: Binding(get: { model.preferences.budget }, set: { value in if let value, value >= 0 { model.edit { $0.budget = value } } }), prefix: "₹", width: 130, waits: true)
                NumberField("Rupees per dollar", value: Binding(get: { model.preferences.policy.rate?.inrPerUSD }, set: { value in if let value, value > 0, value != model.preferences.policy.rate?.inrPerUSD { model.edit { $0.policy.rate = ExchangeRate(inrPerUSD: value, date: Date(), source: "Entered by you") } } }), prefix: "₹", width: 130, waits: true)
                NumberField("GST", value: percent(\.policy.taxRate), prefix: "%", width: 90, waits: true)
                NumberField("Card's foreign fee", value: percent(\.policy.foreignFeeRate), prefix: "%", width: 110, waits: true)
                Spacer()
            }
            if let rate = model.preferences.policy.rate { Text("Exchange rate from \(rate.source), \(When.day(rate.date)). It refreshes daily while price checks are on.").font(.small).foregroundStyle(Ink.tertiary) }
            Text("GST and the card fee are added to dollar prices that don't include them. Check both against a card statement: 18% and 3.5% are common, but your bank decides the fee.").font(.small).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func percent(_ path: WritableKeyPath<Preferences, Decimal>) -> Binding<Decimal?> {
        Binding(get: { model.preferences[keyPath: path] * 100 }, set: { value in if let value, value >= 0, value <= 100 { model.edit { $0[keyPath: path] = value / 100 } } })
    }

    private var notifications: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Notifications", notificationDetail) {
                if let access = model.notificationAccess, access != .allowed {
                    Button(access == .notAsked ? "Allow notifications" : "Open System Settings") { model.allowNotifications() }.buttonStyle(QuietButtonStyle(tint: Ink.blue))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Gap.xl), GridItem(.flexible(), spacing: Gap.xl)], alignment: .leading, spacing: 10) {
                ForEach(AlertKind.allCases) { kind in
                    SwitchRow(title: kind.title, isOn: Binding(get: { model.preferences.alerts.enabled.contains(kind) }, set: { on in
                        model.edit { if on { $0.alerts.enabled.insert(kind) } else { $0.alerts.enabled.remove(kind) } }
                        if on, model.notificationAccess == .notAsked { model.allowNotifications() }
                    }))
                }
            }
            HStack(spacing: Gap.xl) {
                Stepper(value: model.binding(\.alerts.limitThreshold), in: 50...95, step: 5) { Text("Warn at \(Int(model.preferences.alerts.limitThreshold))% of a limit").font(.system(size: 13)).foregroundStyle(Ink.text) }.accessibilityLabel("Warn at this percentage of a limit")
                Stepper(value: model.binding(\.alerts.renewalLeadDays), in: 1...14) { Text("Remind \(Phrase.count(model.preferences.alerts.renewalLeadDays, "day")) before a renewal").font(.system(size: 13)).foregroundStyle(Ink.text) }.accessibilityLabel("Days of notice before a renewal")
                Stepper(value: model.binding(\.alerts.minimumSaving), in: 50...2_000, step: 50) { Text("Mention savings from \(INRFormat.string(model.preferences.alerts.minimumSaving)) a month").font(.system(size: 13)).foregroundStyle(Ink.text) }.accessibilityLabel("Smallest monthly saving to mention")
                    .accessibilityValue(INRFormat.string(model.preferences.alerts.minimumSaving))
            }
        }
    }
    private var notificationDetail: String {
        switch model.notificationAccess {
        case .notAsked: "Alerts only appear in the sidebar until you allow notifications."
        case .off: "Notifications are off for Agent ROI in System Settings, so alerts only appear in the sidebar."
        case .allowed, nil: "Sent by your Mac. Nothing leaves it."
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("General")
            HStack { Text("Appearance").font(.system(size: 13)).foregroundStyle(Ink.text); Spacer(); SegmentBar(options: [(Preferences.Appearance.system, "Match system"), (.light, "Light"), (.dark, "Dark")], selection: model.binding(\.appearance)) }
            SwitchRow(title: "Show Claude's tightest limit in the menu bar", isOn: model.binding(\.menuBarShowsLimit))
            SwitchRow(title: "Check prices and exchange rates automatically", detail: "Prices weekly, exchange rate daily. Only public pages are read, and nothing about you is sent.", isOn: model.binding(\.marketEnabled))
            SwitchRow(title: "Open at login", detail: login == .needsApproval ? "Waiting for your approval in System Settings." : "Starts quietly in the menu bar.", isOn: Binding(get: { login == .on }, set: { on in
                login = on ? .on : .off
                Task {
                    do { login = try await LoginItem.set(on); if login == .needsApproval { LoginItem.openSettings() } } catch { model.show(error.localizedDescription, .problem); login = await LoginItem.state() }
                }
            }))
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Privacy and data", "Stored only on this Mac: token counts, model names, times, prices, your subscriptions and settings. Never prompts, replies, code or file names.")
            HStack(spacing: Gap.s) {
                Button("Export everything…") { model.exportJSON() }.buttonStyle(QuietButtonStyle())
                Button("Export usage as CSV…") { model.exportCSV() }.buttonStyle(QuietButtonStyle())
                Button("Show in Finder") { SystemSettings.reveal(Store.folder) }.buttonStyle(QuietButtonStyle())
                Spacer()
                Menu("Delete usage from") { ForEach([ProviderID.anthropic, .copilot, .openAI, .cursor]) { id in Button(model.descriptor(id).name + "…") { deletes = id } } }.fixedSize().disabled(model.isDemo)
                Button("Delete everything…") { confirmsDeletion = true }.buttonStyle(QuietButtonStyle(tint: Ink.red)).disabled(model.isDemo)
            }
            Text("\(Phrase.count(model.eventCount, "usage record")) stored.").font(.small).foregroundStyle(Ink.tertiary)
        }
    }
}

struct SwitchRow: View {
    var title: String
    var detail: String?
    @Binding var isOn: Bool
    init(title: String, detail: String? = nil, isOn: Binding<Bool>) { self.title = title; self.detail = detail; _isOn = isOn }
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13)).foregroundStyle(Ink.text)
                if let detail { Text(detail).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Gap.m)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// The features a replacement must have. Anything missing one is ruled out, however cheap.
struct MustHaves: View {
    @Environment(AppModel.self) private var model
    var showsHeader = true
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            if showsHeader { SectionHeader("What a replacement needs", "A plan without a must-have is ruled out, however cheap it is") }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Gap.xl, alignment: .top), count: 2), alignment: .leading, spacing: Gap.m) {
                ForEach(Capability.allCases) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Gap.m) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.rowTitle).foregroundStyle(Ink.text)
                            Text(item.relevance).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: Gap.s)
                        RequirementPicker(capability: item).frame(width: 124)
                    }
                }
            }
            if !model.preferences.excludedProviders.isEmpty {
                HStack(spacing: Gap.s) {
                    Text("Left out of comparisons:").font(.note).foregroundStyle(Ink.secondary)
                    ForEach(model.preferences.excludedProviders.sorted { $0.rawValue < $1.rawValue }) { id in
                        Button { model.edit { $0.excludedProviders.remove(id) } } label: { Label("Include \(model.descriptor(id).name) again", systemImage: "arrow.uturn.backward") }.buttonStyle(QuietButtonStyle())
                    }
                }
            }
        }
    }
}
