import AgentROICore
import AppKit
import Observation
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case overview, usage, subscriptions, alternatives, market, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Overview"
        case .usage: "Usage"
        case .subscriptions: "Subscriptions"
        case .alternatives: "Alternatives"
        case .market: "Market Watch"
        case .settings: "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "arrow.triangle.merge"
        case .usage: "chart.bar.xaxis"
        case .subscriptions: "creditcard"
        case .alternatives: "arrow.left.arrow.right"
        case .market: "binoculars"
        case .settings: "gearshape"
        }
    }
}

/// One automatic or manual source of usage data.
enum Connection: String, Codable, CaseIterable, Identifiable {
    case claudeUsage, claudeLimits, copilot, codex, cursor
    var id: String { rawValue }
    var provider: ProviderID {
        switch self { case .claudeUsage, .claudeLimits: .anthropic; case .copilot: .copilot; case .codex: .openAI; case .cursor: .cursor }
    }
}

struct Notice: Identifiable, Equatable {
    enum Tone { case info, success, problem }
    let id = UUID()
    var text: String
    var tone: Tone = .info
}

/// The app's single source of truth. Views read it; every change goes through one of its methods.
@MainActor @Observable final class AppModel {
    // Facts
    private(set) var subscriptions: [Subscription] = []
    private(set) var invoices: [Invoice] = []
    private(set) var readings: [QuotaReading] = []
    private(set) var catalog = SeedCatalog.state
    private(set) var preferences = Preferences()
    private(set) var connections: [Connection: ConnectionStatus] = [:]
    private(set) var alerts: [Alert] = []
    private(set) var eventCount = 0
    /// Moves forward with the schedule, so views that depend on the time redraw even when no data arrives.
    private(set) var now = Date()
    // Derived
    private(set) var dashboard: Dashboard?
    // Interface state
    var screen: Screen = .overview
    /// The alternative being tried on. `today` means the person went back to what they pay now.
    var selectedPlanID: String?
    static let today = "today"
    var scale = 1.0
    var notice: Notice?
    var editing: Subscription?
    private(set) var isDemo = false
    private(set) var isLoaded = false
    private(set) var busy: Set<RefreshTask> = []
    private(set) var storageProblem: String?

    @ObservationIgnored private var ledger = UsageLedger()
    @ObservationIgnored private var store: Store?
    @ObservationIgnored private var policy = RefreshPolicy()
    @ObservationIgnored private var cursors: [String: FileCursor] = [:]
    @ObservationIgnored private var delivered: Set<String> = []
    @ObservationIgnored private var folderCheckedAt = Date.distantPast
    @ObservationIgnored private var writes: Task<Void, Never>?
    @ObservationIgnored private var pendingWrites = 0
    /// Counts recalculations, so a slow one can't replace a newer one.
    @ObservationIgnored private var calculation = 0
    /// Something changed that the picture on screen doesn't show yet.
    @ObservationIgnored private var isStale = false
    /// Changes when the account is swapped or erased. Work that started before is then thrown away, never mixed in.
    @ObservationIgnored private var account = 0
    @ObservationIgnored private var activity: NSObjectProtocol?
    /// Set by the menu bar item, the one view that always exists.
    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wake: NSObjectProtocol?
    @ObservationIgnored let notifier = Notifier()
    @ObservationIgnored private let transport: HTTPTransport
    init(transport: HTTPTransport = URLSessionTransport()) { self.transport = transport }

    var clock: LocalClock { .india }
    var cost: CostEngine { CostEngine(policy: preferences.policy) }
    var needsOnboarding: Bool { isLoaded && !isDemo && !preferences.hasOnboarded }

    // MARK: Start

    func start(demo: Bool = false) async {
        guard !isLoaded else { return }
        notifier.activate()
        notifier.onOpen = { [weak self] kind in self?.screen = Self.destination(kind); self?.showWindow() }
        if demo { enterDemo() } else { await load() }
        isLoaded = true
        runSchedule()
    }

    private func runSchedule() {
        // Without this, macOS slows down an app that has no window open and the figure in the menu bar goes stale.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keeping usage limits current in the menu bar")
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(30), tolerance: .seconds(15))
            }
        }
    }

    private func load() async {
        do {
            let store: Store
            if let open = self.store { store = open } else { store = try await Store.open() }
            self.store = store
            subscriptions = try await document("subscriptions", from: store) ?? []
            invoices = try await document("invoices", from: store) ?? []
            preferences = try await document("preferences", from: store) ?? Preferences()
            connections = try await document("connections", from: store) ?? [:]
            policy = try await document("schedule", from: store) ?? RefreshPolicy()
            cursors = try await document("cursors", from: store) ?? [:]
            delivered = try await document("delivered", from: store) ?? []
            alerts = try await document("alerts", from: store) ?? []
            if var saved: CatalogState = try await document("catalog", from: store) { saved.adoptNewSeeds(SeedCatalog.state); catalog = saved }
            ledger = UsageLedger(try await store.events())
            readings = try await store.readings()
            eventCount = ledger.events.count
            storageProblem = nil
        } catch {
            // Keep working in memory, and say so, rather than overwrite a file that might be recoverable.
            store = nil
            storageProblem = "Saved data couldn't be opened, so changes won't be kept. \(error.localizedDescription)"
        }
        refreshHelper()
        await compute()
    }

    private func document<T: Decodable>(_ key: String, from store: Store) async throws -> T? {
        try await store.document(key).map { try JSONDecoder().decode(T.self, from: $0) }
    }
    private func save<T: Encodable>(_ value: T, as key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write { try await $0.save(data, as: key) }
    }
    /// One write after another, so a newer value can never be overtaken by an older one.
    private func write(_ work: @escaping (Store) async throws -> Void) {
        guard !isDemo, let store else { return }
        let previous = writes
        pendingWrites += 1
        writes = Task {
            defer { pendingWrites -= 1 }
            await previous?.value
            do { try await work(store) } catch { storageProblem = "Changes couldn't be saved. \(error.localizedDescription)" }
        }
    }
    var hasPendingWrites: Bool { pendingWrites > 0 }
    /// Called before quitting.
    func flush() async { await writes?.value }

    // MARK: Derived picture

    /// Recomputes off the main thread. Only the newest request wins.
    func refresh() { now = Date(); isStale = true; Task { if isStale { await compute() } } }

    private func compute() async {
        calculation += 1; isStale = false
        let current = calculation
        let coverage = Dictionary(grouping: connections.filter { $0.key != .claudeLimits && $0.value.state != .off }, by: { $0.key.provider }).compactMapValues { $0.first?.value.coverage }
        let input = Dashboard.Input(subscriptions: subscriptions, invoices: invoices, events: ledger.sorted, readings: readings, coverage: coverage, catalog: catalog, preferences: preferences, now: Date())
        let result = await Task.detached(priority: .userInitiated) { Dashboard(input) }.value
        guard current == calculation else { return }
        withAnimation(.smooth(duration: 0.6)) {
            dashboard = result
            if selectedPlanID == nil || (selectedPlanID != Self.today && catalog.plan(selectedPlanID) == nil) { selectedPlanID = result.report.headline.planID }
            if isDemo, alerts.isEmpty { alerts = AlertRules.evaluate(result, readings: readings, market: [], preferences: preferences.alerts, delivered: []) }
        }
    }

    var selectedEvaluation: PlanEvaluation? { evaluation(selectedPlanID) }
    /// Cheap enough to call on every frame while the workload slider moves.
    func evaluation(_ id: String?) -> PlanEvaluation? {
        guard let dashboard, let plan = catalog.plan(id) else { return nil }
        return scale == 1 ? dashboard.report.evaluation(id) ?? dashboard.evaluator.evaluate(plan) : dashboard.evaluator.evaluate(plan, scale: scale)
    }
    func quota(_ provider: ProviderID, _ window: QuotaWindow, now: Date = Date()) -> QuotaStatus { QuotaStatus.resolve(readings, provider: provider, window: window, now: now) }
    /// The Claude limit closest to running out, for the menu bar.
    var tightestClaudeLimit: Double? { [QuotaWindow.fiveHour, .weekly].compactMap { quota(.anthropic, $0, now: now).percent }.max() }
    func descriptor(_ id: ProviderID) -> ProviderDescriptor { catalog.descriptor(id) }

    // MARK: Changes

    func edit(_ change: (inout Preferences) -> Void) {
        var copy = preferences; change(&copy)
        guard copy != preferences else { return }
        preferences = copy; save(copy, as: "preferences"); refresh()
    }
    func binding<T>(_ path: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { self.preferences[keyPath: path] }, set: { value in self.edit { $0[keyPath: path] = value } })
    }
    func setSubscriptions(_ items: [Subscription]) { subscriptions = items; save(items, as: "subscriptions"); refresh() }

    /// Saves one subscription. Returns what's wrong when it doesn't fit the combined amount.
    @discardableResult func upsert(_ item: Subscription) -> String? {
        do { setSubscriptions(try PoolAllocator.upserting(item, in: subscriptions, cost: cost)); return nil } catch { return error.localizedDescription }
    }
    func remove(_ item: Subscription) { setSubscriptions(PoolAllocator.removing(item.id, from: subscriptions, cost: cost)) }
    /// What is still unassigned from the combined amount.
    var unassigned: Subscription? { subscriptions.first(where: \.isPlaceholder) }

    func add(_ invoice: Invoice) { invoices.append(invoice); invoices.sort { $0.date > $1.date }; save(invoices, as: "invoices"); refresh() }
    func remove(_ invoice: Invoice) { invoices.removeAll { $0.id == invoice.id }; save(invoices, as: "invoices"); refresh() }

    func setCheckoutPrice(_ price: ListPrice?, for plan: String) { catalog.setCheckoutPrice(price, for: plan, now: Date()); save(catalog, as: "catalog"); refresh() }
    func add(_ provider: ProviderDescriptor, plan: Plan?, watch: URL?) {
        catalog.customProviders.append(provider)
        if let plan { catalog.plans.append(plan) }
        if let watch { catalog.customSources.append(PricingSource(id: "custom-\(provider.id.rawValue)", provider: provider.id, title: "\(provider.name) pricing", url: watch, reader: .watch, isCustom: true)) }
        save(catalog, as: "catalog"); refresh()
    }
    func addSource(title: String, url: URL, provider: ProviderID) {
        catalog.customSources.append(PricingSource(id: "custom-\(StableHash.hex(url.absoluteString))", provider: provider, title: title, url: url, reader: .watch, isCustom: true))
        save(catalog, as: "catalog")
    }
    func removeSource(_ source: PricingSource) { catalog.customSources.removeAll { $0.id == source.id }; catalog.status[source.id] = nil; save(catalog, as: "catalog") }

    func show(_ text: String, _ tone: Notice.Tone = .info) { withAnimation(.snappy) { notice = Notice(text: text, tone: tone) } }

    // MARK: Connections

    var statusLine: StatusLineIntegration {
        let config = TranscriptScanner.defaultRoot().deletingLastPathComponent()
        return StatusLineIntegration(settingsURL: config.appending(path: "settings.json"), stateURL: Store.folder.appending(path: "statusline.json"), helperPath: Self.helper.path)
    }
    private static let helper = Store.folder.appending(path: "bin/agentroi-statusline")
    private var limitLog: QuotaLog { QuotaLog(url: Store.folder.appending(path: "claude-limits.jsonl")) }
    var transcriptRoot: URL { preferences.claudeFolder.map { URL(fileURLWithPath: $0) } ?? TranscriptScanner.defaultRoot() }

    /// The helper lives outside the app bundle, so moving or renaming the app can't break Claude Code's status line.
    private func refreshHelper() {
        guard !isDemo, statusLine.status() == .on else { return }
        try? installHelper()
    }
    static var bundledHelper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/agentroi-statusline")
    private func installHelper() throws {
        let bundled = Self.bundledHelper, files = FileManager.default
        guard files.fileExists(atPath: bundled.path) else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The status line helper is missing from this copy of the app. Build it again with scripts/build-app.sh."]) }
        if files.contentsEqual(atPath: bundled.path, andPath: Self.helper.path) { return }
        try files.createDirectory(at: Self.helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fresh = Self.helper.appendingPathExtension("new")
        try? files.removeItem(at: fresh)
        try files.copyItem(at: bundled, to: fresh)
        if files.fileExists(atPath: Self.helper.path) { _ = try files.replaceItemAt(Self.helper, withItemAt: fresh) } else { try files.moveItem(at: fresh, to: Self.helper) }
    }

    func setClaudeUsage(_ on: Bool) {
        edit { $0.claudeEnabled = on }
        if on { Task { await sync(.claudeUsage) } } else { disconnect(.claudeUsage) }
    }
    func setClaudeLimits(_ on: Bool) {
        do {
            if on { try installHelper(); try statusLine.install(); set(.claudeLimits, ConnectionStatus(state: .ok, lastSuccess: nil, message: "Waiting for your next Claude Code reply")) }
            else { try statusLine.uninstall(); disconnect(.claudeLimits) }
        } catch { set(.claudeLimits, ConnectionStatus(state: on ? .failed : .ok, message: error.localizedDescription)); show(error.localizedDescription, .problem) }
    }
    func connectCopilot(token: String) async -> Bool {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await CopilotClient(transport: transport).sync(token: token, lastSyncedDay: nil, now: Date())
            try Keychain.save(token, as: Keychain.copilotToken)
            edit { $0.copilotEnabled = true; $0.copilotLogin = result.login }
            absorb(result)
            return true
        } catch { set(.copilot, ConnectionStatus(state: .failed, message: Self.explain(error))); return false }
    }
    func disconnectCopilot() { Keychain.delete(Keychain.copilotToken); edit { $0.copilotEnabled = false; $0.copilotLogin = nil }; disconnect(.copilot) }
    func setCodex(_ on: Bool) {
        edit { $0.codexEnabled = on }
        if on { Task { await sync(.codex) } } else { disconnect(.codex) }
    }
    func setWatchedFolder(_ url: URL?) {
        edit { $0.watchedFolder = url?.path }
        folderCheckedAt = .distantPast
        if url != nil { Task { await sync(.watchedFolder) } }
    }

    /// Turning a source off keeps its history but stops vouching for the days that follow.
    private func disconnect(_ connection: Connection) {
        guard var status = connections[connection] else { return }
        status.state = .off; status.message = nil
        set(connection, status); refresh()
    }
    private func set(_ connection: Connection, _ status: ConnectionStatus) {
        withAnimation(.smooth) { connections[connection] = status }
        save(connections, as: "connections")
    }
    private func succeed(_ connection: Connection, message: String? = nil, from: Date? = nil, through: Date = Date()) {
        let old = connections[connection]?.coverage
        set(connection, ConnectionStatus(state: .ok, lastSuccess: Date(), message: message, coverage: Coverage(from: [old?.from, from].compactMap { $0 }.min(), through: max(through, old?.through ?? through))))
    }
    private func fail(_ connection: Connection, _ error: Error) {
        var status = connections[connection] ?? ConnectionStatus()
        status.state = .failed; status.message = Self.explain(error)
        set(connection, status)
    }
    private static func explain(_ error: Error) -> String {
        if let offline = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .timedOut].contains(offline.code) { return "You're offline. The last synced data is still shown." }
        return error.localizedDescription
    }

    // MARK: Schedule

    private func isEnabled(_ task: RefreshTask) -> Bool {
        switch task {
        case .claudeLimits: connections[.claudeLimits]?.state ?? .off != .off
        case .claudeUsage: preferences.claudeEnabled
        case .watchedFolder: preferences.watchedFolder != nil
        case .codex: preferences.codexEnabled
        case .copilot: preferences.copilotEnabled
        case .exchangeRate, .market: preferences.marketEnabled && preferences.hasOnboarded
        }
    }

    /// Runs whatever is due. Called every 30 seconds, and straight after the Mac wakes.
    func tick() async {
        now = Date()
        guard isLoaded, !isDemo else { return }
        for task in policy.due(now: Date()) where isEnabled(task) { await sync(task) }
        // What was just read may be worth an alert now, not at the next tick.
        if isStale || dashboard.map({ Date().timeIntervalSince($0.now) > 600 }) == true { await compute() }
        await sendAlerts()
    }
    func syncEverything() {
        Task {
            let tasks = RefreshTask.allCases.filter { isEnabled($0) && $0 != .market }
            for task in tasks { await sync(task) }
            await compute(); await sendAlerts()
            let failing = Connection.allCases.filter { connections[$0]?.state == .failed }
            if let first = failing.first { show(failing.count == 1 ? "\(first.title): \(connections[first]?.message ?? "couldn't sync")" : "\(Phrase.list(failing.map(\.title))) couldn't sync. Subscriptions says why.", .problem) }
            else if tasks.allSatisfy({ $0 == .exchangeRate }) { show("Nothing is connected yet. Connect a source in Subscriptions.") }
            else { show("Everything is up to date", .success) }
        }
    }

    func sync(_ task: RefreshTask) async {
        guard !isDemo, !busy.contains(task) else { return }
        busy.insert(task)
        defer { busy.remove(task) }
        let started = account
        var succeeded = true
        switch task {
        case .claudeLimits: readLimits()
        case .claudeUsage: await scanClaude()
        case .watchedFolder: await scanFolder()
        case .codex: succeeded = await syncCodex()
        case .copilot: succeeded = await syncCopilot()
        case .exchangeRate: succeeded = await syncRate()
        case .market: succeeded = await checkMarket()
        }
        guard started == account else { return }
        policy.record(task, succeeded: succeeded, at: Date()); save(policy, as: "schedule")
    }

    private func merge(_ events: [UsageEvent]) -> UsageLedger.MergeResult {
        let result = ledger.merge(events)
        guard !result.changedIDs.isEmpty else { return result }
        eventCount = ledger.events.count
        let changed = result.changedIDs.compactMap { ledger.events[$0] }
        write { try await $0.save(events: changed) }
        refresh()
        return result
    }
    private func merge(_ incoming: [QuotaReading]) -> Bool {
        let known = Set(readings.map(\.id)), fresh = incoming.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return false }
        readings += fresh
        write { try await $0.save(readings: fresh) }
        refresh()
        return true
    }

    private func readLimits() {
        switch statusLine.status() {
        case .on:
            let found = limitLog.read()
            _ = merge(found)
            if let latest = found.map(\.observedAt).max() { succeed(.claudeLimits, through: latest) }
        case .replacedByAnotherTool: fail(.claudeLimits, CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Another tool replaced the status line. Turn limit tracking off and on to add it again."]))
        case .unreadable(let reason): fail(.claudeLimits, CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: reason]))
        case .off: disconnect(.claudeLimits)
        }
    }

    private func scanClaude() async {
        let root = transcriptRoot, known = cursors
        guard FileManager.default.fileExists(atPath: root.path) else {
            fail(.claudeUsage, CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "No Claude Code sessions in \(root.path(percentEncoded: false)). Choose another folder if you moved it."])); return
        }
        let started = account
        let result = await Task.detached(priority: .utility) { TranscriptScanner(root: root).scan(cursors: known) }.value
        guard started == account else { return }
        _ = merge(result.events)
        cursors = result.cursors; save(cursors, as: "cursors")
        succeed(.claudeUsage, message: "\(Phrase.count(result.filesSeen, "session file"))\(result.malformed > 0 ? ", \(result.malformed) unreadable lines skipped" : "")")
    }

    private func scanFolder() async {
        guard let path = preferences.watchedFolder else { return }
        guard FileManager.default.fileExists(atPath: path) else {
            fail(.cursor, CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The watched folder \(path) can't be found. Choose it again."])); return
        }
        for file in Files.exports(in: URL(fileURLWithPath: path), after: folderCheckedAt) {
            _ = importCSV(at: file.url, quiet: true)
            folderCheckedAt = max(folderCheckedAt, file.modified)
        }
    }

    /// Adds a Cursor or GitHub export. Rows already present are recognised and skipped.
    @discardableResult func importCSV(at url: URL, quiet: Bool = false) -> Bool {
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url), exported = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            let result = try UsageCSVImporter.parse(String(decoding: data, as: UTF8.self)), merged = merge(result.events)
            let connection: Connection = result.provider == .copilot ? .copilot : .cursor
            succeed(connection, message: result.notes.first, from: result.events.map(\.timestamp).min(), through: exported)
            if !quiet {
                let name = descriptor(result.provider).name
                show(merged.inserted + merged.updated == 0 ? "Nothing new. Every row in this \(name) export was already here." : "Added \(Phrase.count(merged.inserted, "\(name) record"))\(merged.duplicates > 0 ? ", skipped \(merged.duplicates) already here" : "")", .success)
            }
            return true
        } catch { if !quiet { show(error.localizedDescription, .problem) }; return false }
    }

    func chooseCSV() { if let url = Files.chooseFile("Choose a usage CSV exported from Cursor or GitHub") { importCSV(at: url) } }
    /// Usage the provider itself marked as billed on top of the plan, over 30 days. Nil when it never says.
    func billedUsage(_ provider: ProviderID) -> Decimal? {
        let since = Date().addingTimeInterval(-30 * 86_400), billed = ledger.sorted.filter { $0.provider == provider && $0.timestamp > since }.compactMap(\.billedUSD)
        return billed.isEmpty ? nil : billed.reduce(0, +)
    }

    private func syncCodex() async -> Bool {
        guard let binary = CodexAppServer.locate(extra: preferences.codexPath) else { fail(.codex, CodexAppServer.Failure.notInstalled); return false }
        let started = account
        do {
            let snapshot = try await CodexAppServer.fetch(binary: binary)
            guard started == account else { return false }
            _ = merge(snapshot.events); _ = merge(snapshot.readings)
            succeed(.codex, message: snapshot.planType.map { "Signed in on the \($0) plan" }, from: snapshot.events.map(\.timestamp).min())
            return true
        } catch { if started == account { fail(.codex, error) }; return false }
    }

    private func absorb(_ result: CopilotClient.Sync) {
        _ = merge(result.events)
        succeed(.copilot, message: "Signed in as \(result.login)", from: result.daysSynced.min())
    }
    private func syncCopilot() async -> Bool {
        guard let token = Keychain.read(Keychain.copilotToken) else { fail(.copilot, CopilotError.badToken); return false }
        let started = account
        do {
            let result = try await CopilotClient(transport: transport).sync(token: token, lastSyncedDay: connections[.copilot]?.lastSuccess, now: Date())
            guard started == account else { return false }
            absorb(result)
            return true
        } catch { if started == account { fail(.copilot, error) }; return false }
    }
    private func syncRate() async -> Bool {
        let started = account
        guard let rate = try? await FXClient.latest(transport: transport), started == account else { return false }
        edit { $0.policy.rate = rate }
        return true
    }

    /// Reads every official source. A failure leaves that source's last verified values in place.
    private func checkMarket() async -> Bool {
        let started = account
        let outcomes = await DiscoveryEngine(transport: transport).check(catalog.sources)
        guard started == account else { return false }
        var next = catalog, fresh: [MarketEvent] = []
        for outcome in outcomes { fresh += next.apply(outcome) }
        let reached = outcomes.contains { if case .success = $0.result { true } else { false } }
        if reached { next.lastFullCheck = Date() }
        catalog = next; save(next, as: "catalog")
        await compute()
        pendingMarket += fresh
        return reached
    }
    @ObservationIgnored private var pendingMarket: [MarketEvent] = []
    func checkMarketNow() {
        Task {
            await sync(.market)
            let failed = catalog.sources.filter { catalog.status[$0.id]?.health != .ok }.count
            if failed == catalog.sources.count { show("No source could be reached. The last verified prices are still shown.", .problem) }
            else { show(failed == 0 ? "All \(catalog.sources.count) sources checked" : "\(catalog.sources.count - failed) of \(catalog.sources.count) sources checked. The rest kept their last verified values.", failed == 0 ? .success : .info) }
        }
    }

    // MARK: Alerts

    var unseenAlerts: Int { alerts.filter { $0.at > preferences.alertsSeenAt ?? .distantPast }.count }
    func markAlertsSeen() { edit { $0.alertsSeenAt = Date() } }

    /// Nil until it has been looked up.
    private(set) var notificationAccess: Notifier.Access?
    func checkNotificationAccess() async { notificationAccess = await notifier.access() }
    func allowNotifications() {
        Task {
            let asked = notificationAccess == .notAsked
            notificationAccess = await notifier.allow()
            // Still unasked means macOS refused to ask, which it does for a copy it doesn't trust yet.
            if asked, notificationAccess == .notAsked { show("macOS didn't ask about notifications for this copy. Move Agent ROI to Applications, open it from there and try again.", .problem) }
        }
    }

    private func sendAlerts() async {
        guard !isDemo, let dashboard, preferences.hasOnboarded else { return }
        let market = pendingMarket; pendingMarket = []
        let found = AlertRules.evaluate(dashboard, readings: readings, market: market, preferences: preferences.alerts, delivered: delivered)
        guard !found.isEmpty else { return }
        // Marked as delivered first, so a check that runs in the meantime can't send them twice.
        delivered.formUnion(found.map(\.id)); save(delivered, as: "delivered")
        withAnimation(.smooth) { alerts = Array((found + alerts).prefix(60)) }
        save(alerts, as: "alerts")
        if await notifier.access() == .allowed { for alert in found.prefix(4) { await notifier.send(alert) } }
    }
    static func destination(_ kind: AlertKind) -> Screen {
        switch kind { case .betterPlan, .savings: .alternatives; case .limit, .reset: .overview; case .underused, .renewal: .subscriptions; case .price: .market }
    }

    // MARK: Onboarding, demo, data

    func finishOnboarding() {
        edit { $0.hasOnboarded = true }
        screen = .overview
        Task { await tick() }
    }

    func enterDemo() {
        let bundle = DemoData.make(now: Date())
        account += 1
        isDemo = true
        subscriptions = bundle.subscriptions; invoices = bundle.invoices; ledger = UsageLedger(bundle.events); readings = bundle.readings; catalog = bundle.catalog; preferences = bundle.preferences
        eventCount = ledger.events.count; alerts = []; selectedPlanID = nil; scale = 1; screen = .overview
        connections = [.claudeUsage: .init(state: .ok, lastSuccess: Date()), .claudeLimits: .init(state: .ok, lastSuccess: Date()), .copilot: .init(state: .ok, lastSuccess: Date(), coverage: bundle.coverage[.copilot]!),
                       .codex: .init(state: .ok, lastSuccess: Date(), coverage: bundle.coverage[.openAI]!), .cursor: .init(state: .ok, lastSuccess: Date(), coverage: bundle.coverage[.cursor]!)]
        refresh()
    }
    /// Drops the sample account from memory and reads the real one back from disk.
    func exitDemo() {
        account += 1
        isDemo = false; isLoaded = false
        subscriptions = []; invoices = []; ledger = UsageLedger(); readings = []; catalog = SeedCatalog.state; preferences = Preferences(); connections = [:]; dashboard = nil; selectedPlanID = nil; scale = 1; alerts = []
        Task { await flush(); await load(); isLoaded = true; await tick() }
    }

    func exportJSON() {
        let bundle = ExportBundle(exportedAt: Date(), subscriptions: subscriptions, invoices: invoices, usage: ledger.sorted, limits: readings, catalog: catalog, preferences: preferences)
        export("Agent ROI export.json") { try bundle.json() }
    }
    func exportCSV() { let events = ledger.sorted; export("Agent ROI usage.csv") { Data(UsageCSV.string(events).utf8) } }
    private func export(_ name: String, _ make: () throws -> Data) {
        do { if let url = try Files.save(try make(), suggested: name) { show("Saved \(url.lastPathComponent)", .success) } } catch { show(error.localizedDescription, .problem) }
    }
    /// Disconnects the source first. Otherwise the next sync would simply bring the data back.
    func deleteUsage(_ provider: ProviderID) {
        guard !isDemo else { return }
        switch provider {
        case .anthropic: setClaudeUsage(false); setClaudeLimits(false); cursors = [:]; save(cursors, as: "cursors"); try? FileManager.default.removeItem(at: limitLog.url)
        case .copilot: disconnectCopilot()
        case .openAI: setCodex(false)
        case .cursor: setWatchedFolder(nil)
        default: break
        }
        ledger.remove(provider: provider); readings.removeAll { $0.provider == provider }; eventCount = ledger.events.count
        for connection in Connection.allCases where connection.provider == provider { connections[connection] = nil }
        save(connections, as: "connections")
        write { try await $0.deleteUsage(provider: provider) }
        refresh()
    }
    /// Removes everything this app stored, including the status line entry and the GitHub token. Claude Code's own files are untouched.
    func deleteEverything() async {
        guard !isDemo else { return }
        do { try statusLine.uninstall() } catch { show(error.localizedDescription, .problem); return }
        account += 1
        Keychain.delete(Keychain.copilotToken)
        _ = try? await LoginItem.set(false)
        await flush()
        do { try await store?.deleteEverything() } catch { show(error.localizedDescription, .problem); return }
        for file in [limitLog.url, Self.helper.deletingLastPathComponent()] { try? FileManager.default.removeItem(at: file) }
        subscriptions = []; invoices = []; ledger = UsageLedger(); readings = []; catalog = SeedCatalog.state; preferences = Preferences(); connections = [:]; policy = RefreshPolicy(); cursors = [:]; delivered = []; alerts = []; pendingMarket = []
        eventCount = 0; dashboard = nil; selectedPlanID = nil; scale = 1
        await compute()
    }
}
