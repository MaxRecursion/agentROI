import AgentROICore
import Foundation

// Developer checks against real pages and real files. Prints counts and prices only, never message content.
let arguments = Array(CommandLine.arguments.dropFirst()), now = Date()

switch arguments.first {
case "live":
    // Reads every official source and shows what differs from the built-in catalogue.
    var catalog = SeedCatalog.state
    let outcomes = await DiscoveryEngine(transport: URLSessionTransport()).check(catalog.sources, now: now)
    for outcome in outcomes {
        let events = catalog.apply(outcome), status = catalog.status[outcome.source.id]
        var detail = status?.message ?? ""
        if case .success(let e) = outcome.result { detail = "plans \(e.plans.count)  models \(e.table?.rates.count ?? 0)  news \(e.feed.count)\(e.fingerprint == nil ? "" : "  fingerprint")" }
        print("\(status?.health.rawValue ?? "?")\t\(outcome.source.id)\t\(detail)")
        if case .success(let e) = outcome.result { for plan in e.plans { print("\t\(plan.planID ?? "NEW")  \(plan.name)  \(plan.prices.map { $0.money.formatted + "/" + $0.cycle.rawValue }.joined(separator: ", "))") } }
        for event in events.prefix(4) { print("\t! \(event.kind.rawValue): \(event.title) — \(event.detail.prefix(110))") }
    }
    do { let rate = try await FXClient.latest(transport: URLSessionTransport()); print("fx\t\(rate.inrPerUSD)\t\(rate.date)") } catch { print("fx failed: \(error.localizedDescription)") }

case "scan":
    let root = arguments.count > 1 ? URL(fileURLWithPath: arguments[1]) : TranscriptScanner.defaultRoot()
    let started = Date(), first = TranscriptScanner(root: root).scan()
    var ledger = UsageLedger()
    let merged = ledger.merge(first.events), tokens = ledger.sorted.compactMap(\.tokens).reduce(TokenCounts(), +)
    print("files \(first.filesSeen), read \(first.filesRead), malformed \(first.malformed), \(Int(Date().timeIntervalSince(started) * 1000)) ms")
    print("requests \(merged.inserted), repeats folded \(merged.updated + merged.duplicates), sessions \(Set(ledger.sorted.compactMap(\.sessionID)).count)")
    print("input \(tokens.input) output \(tokens.output) cache write \(tokens.cacheWrite) cache read \(tokens.cacheRead)")
    let second = TranscriptScanner(root: root).scan(cursors: first.cursors)
    print("second pass: \(second.events.count) new records from \(second.filesRead) files")

case "codex":
    guard let binary = arguments.count > 1 ? URL(fileURLWithPath: arguments[1]) : CodexAppServer.locate() else { print("codex not found"); exit(1) }
    do { let snapshot = try await CodexAppServer.fetch(binary: binary); print("plan \(snapshot.planType ?? "?"), readings \(snapshot.readings.count), days \(snapshot.events.count)") } catch { print("codex: \(error.localizedDescription)") }

default:
    print("usage: agentroi-probe live | scan [folder] | codex [binary]")
}
if arguments.first == "demo" {
    let bundle = DemoData.make(now: now), started = Date(), dashboard = Dashboard(bundle.input(now: now)), elapsed = Date().timeIntervalSince(started)
    let report = dashboard.report
    print("events \(bundle.events.count), readings \(bundle.readings.count), computed in \(Int(elapsed * 1000)) ms (debug)")
    print("\(report.headline.answer): \(report.headline.title) | \(report.headline.detail)")
    for r in report.recommendations { print(" \(r.isDefinitive ? "●" : "○") \(r.kind.title): \(r.title) — \(r.detail)") }
    for g in report.gaps { print(" gap: \(g.title)") }
    for e in report.evaluations where !e.plan.isFree { print("  \(e.plan.name)\t\(e.proposedMonthly.map { INRFormat.string($0) } ?? "–")\t\(e.verdict.title)\tuse \(e.utilisation.map { String(format: "%.2f", $0) } ?? "–")\t\(e.risk.title)\t\(e.confidence.title)\tfit \(String(format: "%.2f", e.fit))") }
    let sample = dashboard.evaluator.evaluate(dashboard.catalog.plan(DemoData.samplePlanID)!)
    for l in sample.lines { print("  line \(l.provider.rawValue): \(l.explanation)") }
    for s in [0.5, 1, 1.25, 1.5, 2] { let e = dashboard.evaluator.evaluate(sample.plan, scale: s); print("  scale \(s): \(e.verdict.title) extra \(e.extraMonthly.map { INRFormat.string($0) } ?? "?")") }
    let t = Date(); for i in 0..<100 { _ = dashboard.evaluator.report(scale: 1 + Double(i) / 100) }; print("  slider step \(Int(Date().timeIntervalSince(t) * 10)) ms (debug)")
}
