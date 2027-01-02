// Opens the built app and uses it with a real mouse, the way a person would. Every control has to react.
// For GitHub's Macs only: it moves the pointer, and it needs the accessibility permission they already have.
//   swiftc main.swift -o click-test && ./click-test "dist/Agent ROI.app" <folder for pictures>
import AppKit
import ApplicationServices

let app = URL(fileURLWithPath: CommandLine.arguments[1]), pictures = URL(fileURLWithPath: CommandLine.arguments[2])
let home = FileManager.default.temporaryDirectory.appendingPathComponent("click-test-\(UUID().uuidString)")
let claude = home.appendingPathComponent("claude"), support = home.appendingPathComponent("support")
try FileManager.default.createDirectory(at: claude.appendingPathComponent("projects/work"), withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
setvbuf(stdout, nil, _IOLBF, 0)

let display = CGMainDisplayID()

// MARK: Reading the screen through accessibility

struct Node {
    var element: AXUIElement, role = "", subrole = "", labels: [String] = [], value = "", frame = CGRect.zero, window = CGRect.zero, isEnabled = true
    var middle: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}
let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXChildrenAttribute]

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(element, name as CFString, &v); return v }
func read(_ element: AXUIElement) -> (Node, [AXUIElement]) {
    var node = Node(element: element), raw: CFArray?
    AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
    guard let values = raw as NSArray? as? [AnyObject], values.count == attributes.count else { return (node, []) }
    func text(_ i: Int) -> String { (values[i] as? String ?? (values[i] as? NSNumber)?.stringValue ?? "").replacingOccurrences(of: "\n", with: " ") }
    node.role = text(0).replacingOccurrences(of: "AX", with: ""); node.subrole = text(1); node.value = text(4)
    node.labels = (2...5).map(text).filter { !$0.isEmpty }
    if CFGetTypeID(values[6]) == AXValueGetTypeID() { AXValueGetValue(values[6] as! AXValue, .cgPoint, &node.frame.origin) }
    if CFGetTypeID(values[7]) == AXValueGetTypeID() { AXValueGetValue(values[7] as! AXValue, .cgSize, &node.frame.size) }
    node.isEnabled = (values[8] as? NSNumber)?.boolValue ?? true
    return (node, values[9] as? [AXUIElement] ?? [])
}
func nodes(of pid: pid_t) -> [Node] {
    var all: [Node] = []
    func visit(_ element: AXUIElement, _ window: CGRect?, _ depth: Int) {
        var (node, children) = read(element)
        node.window = window ?? node.frame
        all.append(node)
        if depth < 60 { for child in children { visit(child, node.window, depth + 1) } }
    }
    for window in attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] { visit(window, nil, 0) }
    return all
}
var process = Process()
var screen: [Node] { nodes(of: process.processIdentifier) }
func find(_ label: String, _ role: String? = nil, in all: [Node]? = nil) -> Node? {
    let usable = (all ?? screen).filter { (role == nil || $0.role == role) && $0.frame.width > 0 }
    return usable.first { $0.labels.contains(label) } ?? usable.first { $0.labels.contains { $0.hasPrefix(label) } }
}
func shows(_ text: String) -> Bool { screen.contains { $0.labels.contains { $0.contains(text) } } }
func value(_ label: String, _ role: String) -> String { find(label, role)?.value ?? "missing" }
/// What the screen says, without the parts that change by themselves.
func contents() -> [String] { screen.flatMap(\.labels).filter { !$0.contains("resets in") && !$0.contains(" ago") && !$0.contains("just now") } }

// MARK: Hands

let hand = CGEventSource(stateID: .hidSystemState)
func wait(_ seconds: Double) { usleep(useconds_t(seconds * 1_000_000)) }
func mouse(_ type: CGEventType, _ p: CGPoint) {
    let event = CGEvent(mouseEventSource: hand, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    if type != .mouseMoved { event?.setIntegerValueField(.mouseEventClickState, value: 1) }
    event?.post(tap: .cghidEventTap)
}
func move(to p: CGPoint) { for step in 0...6 { mouse(.mouseMoved, CGPoint(x: p.x - 12 + Double(step) * 2, y: p.y)); wait(0.012) } }
func press(at p: CGPoint) { mouse(.leftMouseDown, p); wait(0.06); mouse(.leftMouseUp, p) }
func click(at p: CGPoint) { move(to: p); wait(0.05); press(at: p) }
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] { let event = CGEvent(keyboardEventSource: hand, virtualKey: code, keyDown: down); event?.flags = flags; event?.post(tap: .cghidEventTap); wait(0.03) }
}
func type(_ text: String) {
    for unit in text.utf16 { for down in [true, false] { var u = unit; let event = CGEvent(keyboardEventSource: hand, virtualKey: 0, keyDown: down); event?.flags = []; event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); event?.post(tap: .cghidEventTap); wait(0.02) } }
}
/// Scrolls until the control is inside its window, with the pointer resting where the page is.
func reveal(_ label: String, _ role: String?) -> Node? {
    var direction = 1.0, before: Double?
    for _ in 0..<14 {
        guard let node = find(label, role) else { return nil }
        let view = node.window.insetBy(dx: 2, dy: 2), distance = node.frame.midY - view.midY
        if node.frame.midY > view.minY + 48, node.frame.midY < view.maxY - 14 { return node }
        if let before, abs(distance) > before { direction = -direction }
        before = abs(distance)
        mouse(.mouseMoved, CGPoint(x: view.maxX - 60, y: view.midY)); wait(0.02)
        CGEvent(scrollWheelEvent2Source: hand, units: .pixel, wheelCount: 1, wheel1: Int32(-distance * direction), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        wait(0.25)
    }
    return nil
}

// MARK: Checking

var passed = 0, failed: [String] = []
func picture(_ name: String) {
    let shot = Process(); shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", pictures.appendingPathComponent(name + ".png").path]; try? shot.run(); shot.waitUntilExit()
}
@discardableResult func check(_ what: String, within seconds: Double = 3, _ isTrue: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    repeat { if isTrue() { passed += 1; print("✓", what); return true }; wait(0.1) } while Date() < end
    failed.append(what); print("✗", what); picture("failed-\(failed.count)"); explainCrash(); return false
}
/// If the app is gone, prints why from the report macOS writes, and stops.
func explainCrash() {
    guard process.terminationReason(ifDone: .uncaughtSignal) else { return }
    print("The app crashed.")
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports"); var text: String?
    for _ in 0..<40 where text == nil {
        wait(0.5)
        let reports = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        text = reports.filter { $0.lastPathComponent.hasPrefix("AgentROI") && $0.pathExtension == "ips" }.max { $0.lastPathComponent < $1.lastPathComponent }.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
    if let text, let body = text.firstIndex(of: "\n"), let report = (try? JSONSerialization.jsonObject(with: Data(text[body...].utf8))) as? [String: Any] {
        let images = report["usedImages"] as? [[String: Any]] ?? [], threads = report["threads"] as? [[String: Any]] ?? [], faulting = report["faultingThread"] as? Int ?? 0
        print(report["exception"] ?? "", report["asi"] ?? "")
        for frame in (report["lastExceptionBacktrace"] as? [[String: Any]] ?? []) + (threads.indices.contains(faulting) ? threads[faulting]["frames"] as? [[String: Any]] ?? [] : []).prefix(60) {
            let image = (frame["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0]["name"] as? String : nil } ?? "?"
            print("  ", image, frame["symbol"] ?? frame["imageOffset"] ?? "?", frame["sourceLine"] ?? "")
        }
    }
    print("\(passed) of \(passed + failed.count) checks passed, then it crashed"); exit(1)
}
extension Process { func terminationReason(ifDone reason: TerminationReason) -> Bool { !isRunning && terminationReason == reason } }
/// Clicks a control. Without a more exact expectation, something on the screen has to change.
func use(_ label: String, _ role: String? = "Button", _ what: String? = nil, at point: (Node) -> CGPoint = \.middle, until isTrue: (() -> Bool)? = nil) {
    guard let node = reveal(label, role) else { failed.append("find \(label)"); print("✗ \(label): not on the screen"); return }
    // The pointer arrives first, so that what it lights up on the way isn't taken for the answer.
    move(to: point(node)); wait(0.2)
    let before = contents()
    press(at: point(node))
    check("\(label)\(what.map { ": " + $0 } ?? "")") { isTrue?() ?? (contents() != before) }
    wait(0.35)
}
/// Rests the pointer on a drawing, found by what it says about itself, and expects the words above it to follow.
func point(at text: String, _ x: Double, _ y: Double, _ what: String, until isTrue: () -> Bool) {
    guard let drawing = screen.first(where: { $0.role != "Heading" && $0.role != "StaticText" && $0.labels.contains { $0.contains(text) } }),
          let node = reveal(drawing.labels[0], drawing.role) else { failed.append("find \(text)"); print("✗ \(what): no drawing says \(text)"); return }
    move(to: CGPoint(x: node.frame.minX + node.frame.width * x, y: node.frame.minY + node.frame.height * y)); check(what, isTrue)
}
func open(_ title: String) {
    if let row = find(title, "StaticText") { click(at: row.middle) }
    check("\(title) opens from the sidebar") { find(title == "Overview" ? "Right now" : title, "Heading") != nil }; wait(0.5)
}
func resize(_ width: Double, _ height: Double) {
    guard let window = (attribute(AXUIElementCreateApplication(process.processIdentifier), kAXWindowsAttribute) as? [AXUIElement])?.first else { return }
    var size = CGSize(width: width, height: height); AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!); wait(0.6)
}
/// How bright the lower right corner of the window is, from 0 to 1.
func brightness() -> Double {
    picture("corner"); let file = pictures.appendingPathComponent("corner.png"); defer { try? FileManager.default.removeItem(at: file) }
    guard let image = (try? Data(contentsOf: file)).flatMap(NSBitmapImageRep.init(data:)), let window = find("Agent ROI", "Window")?.frame else { return -1 }
    let scale = Double(image.pixelsWide) / CGDisplayBounds(display).width
    let color = image.colorAt(x: Int((window.maxX - 30) * scale), y: Int((window.maxY - 30) * scale))?.usingColorSpace(.deviceRGB)
    return color.map { Double($0.brightnessComponent) } ?? -1
}
func start(_ arguments: [String]) {
    process = Process(); process.executableURL = app.appendingPathComponent("Contents/MacOS/AgentROI"); process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(["AGENTROI_SUPPORT_DIR": support.path, "CLAUDE_CONFIG_DIR": claude.path]) { $1 }
    try? process.run()
    for _ in 0..<100 where screen.count < 20 { wait(0.1) }
    NSRunningApplication(processIdentifier: process.processIdentifier)?.activate(); wait(1)
}
func quit() { key(12, .maskCommand); check("quits with ⌘Q", within: 6) { !process.isRunning }; if process.isRunning { process.terminate() } }
func menuBarItem() -> Node? {
    guard let bar = attribute(AXUIElementCreateApplication(process.processIdentifier), "AXExtrasMenuBar") else { return nil }
    return read(bar as! AXUIElement).1.first.map { read($0).0 }
}
func clickMenuBar() { if let item = menuBarItem() { click(at: item.middle); wait(0.8) } }
func everythingIsNamed(_ name: String) {
    let controls: Set = ["Button", "PopUpButton", "Slider", "CheckBox", "TextField", "Incrementor", "Switch"], system: Set = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXIncrementPage", "AXDecrementPage", "AXIncrementArrow", "AXDecrementArrow"]
    let all = screen, dates = all.filter { $0.role.contains("Date") }.map { $0.frame.insetBy(dx: -24, dy: -4) }
    // The arrows beside a date belong to the system's own date field, which has a name.
    func isSystemPart(_ node: Node) -> Bool { system.contains(node.subrole) || node.role == "Incrementor" && dates.contains { $0.intersects(node.frame) } }
    let unnamed = all.filter { controls.contains($0.role) && $0.frame.width > 0 && !isSystemPart($0) && Set($0.labels).subtracting([$0.value]).isEmpty }
    for node in unnamed { print("    beside the unnamed \(node.role):", all.filter { $0.frame.width < 300 && $0.frame.insetBy(dx: -24, dy: -4).intersects(node.frame) }.map { "\($0.role) \($0.labels)" }) }
    check("\(name): every control has a name for VoiceOver\(unnamed.isEmpty ? "" : " (\(unnamed.map { "\($0.role) \($0.value)" }.joined(separator: ", ")))")", within: 0) { unnamed.isEmpty }
}

// A bigger screen than the 1024 × 768 these Macs start with.
if let best = (CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode])?.filter({ $0.width <= 1920 && $0.height >= 900 }).max(by: { $0.width * $0.height < $1.width * $1.height }) {
    var change: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&change); CGConfigureDisplayWithDisplayMode(change, display, best, nil); CGCompleteDisplayConfiguration(change, .forSession); wait(1.5)
}

// MARK: The sample account

print("— Overview")
start(["--demo"])
check("the window fits the screen") { find("Agent ROI", "Window").map { CGDisplayBounds(display).contains($0.frame) } ?? false }
check("the foot of the sidebar fits the window") { find("Use my own data", "Button").map { $0.window.maxY - $0.frame.maxY >= 16 } ?? false }
everythingIsNamed("Overview"); picture("overview")
use("Today, ₹", until: { shows("You pay ₹4,954 a month") })
use("Sample Plan (fictional), ₹", "Button", "saves ₹1,455 a month", until: { shows("with Sample Plan (fictional) at ₹3,499 a month saves ₹1,455 a month") })
use("Copilot Pro+, ₹", until: { shows("with Copilot Pro+ at") })
use("Copilot Pro, ₹", until: { shows("with Copilot Pro at") })
use("Compare all", "Button", "opens Alternatives while the ribbons still move", until: { find("Alternatives", "Heading") != nil }); open("Overview")
for (name, scale) in [("Half", "0.5"), ("+25%", "1.25"), ("+50%", "1.5"), ("Double", "2"), ("Current", "1")] { use(name, "Button", "sets the workload", until: { value("Workload", "Slider") == scale }) }
if let slider = reveal("Workload", "Slider") {
    func at(_ share: Double) -> CGPoint { CGPoint(x: slider.frame.minX + 10 + (slider.frame.width - 20) * share, y: slider.frame.midY) }
    move(to: at(0.333)); mouse(.leftMouseDown, at(0.333))
    for step in 0...30 { mouse(.leftMouseDragged, at(0.333 + 0.5 * Double(step) / 30)); wait(0.02) }
    picture("overview-dragging"); mouse(.leftMouseUp, at(0.833))
    check("the workload slider follows the mouse") { (Double(value("Workload", "Slider")) ?? 0) > 1.6 }
}
use("Current", until: { value("Workload", "Slider") == "1" })
use("Show the evidence"); picture("overview-evidence"); key(53); wait(0.6)
use("3 new alerts", "Button", "opens the alerts", until: { shows("Get these as notifications too?") || find("Alerts", "StaticText") != nil }); picture("overview-alerts"); key(53); wait(0.6)
use("Most capacity in budget", "Button", "opens its plan in Alternatives", until: { find("Alternatives", "Heading") != nil })
open("Overview"); use("Compare all", until: { find("Alternatives", "Heading") != nil })

print("— Usage")
open("Usage"); everythingIsNamed("Usage"); picture("usage")
for name in ["7 days", "90 days", "30 days", "Claude", "Copilot", "Cursor", "Everything", "Without cache reads", "All tokens", "Show table", "Show chart"] { use(name) }
point(at: "tracked day", 0.95, 0.5, "the heatmap names the day under the pointer") { screen.contains { $0.labels.contains { $0.range(of: #"day \d+ \w+: .*(tokens|no activity)"#, options: .regularExpression) != nil } } }
point(at: "Busiest on", 0.5, 0.2, "the hours name the hour under the pointer") { screen.contains { $0.labels.contains { $0.range(of: #"^\w{3} \d+:00, .*(tokens|no activity)"#, options: .regularExpression) != nil } } }

print("— Subscriptions")
open("Subscriptions"); everythingIsNamed("Subscriptions"); picture("subscriptions")
use("Claude Pro, ₹"); picture("subscriptions-open")
// On macOS 15 an open row reports its details as part of itself, so this aims at its first line.
use("Claude Pro, ₹", "Button", "closes again", at: { CGPoint(x: $0.middle.x, y: $0.frame.minY + 18) })
use("Add subscription", until: { find("Cancel", "Button") != nil }); everythingIsNamed("Adding a subscription"); use("Cancel", until: { find("Cancel", "Button") == nil })
use("Add a bill", until: { find("Cancel", "Button") != nil }); everythingIsNamed("Adding a bill"); use("Cancel", until: { find("Cancel", "Button") == nil })
use("Show all", until: { find("Show fewer", "Button") != nil })
if let bill = screen.first(where: { $0.role == "Button" && $0.labels.contains { $0.hasPrefix("Delete the ") } })?.labels.first(where: { $0.hasPrefix("Delete the ") }) { use(bill, until: { find(bill, "Button") == nil }) }

print("— Alternatives")
// Wide enough for every column. A narrow window folds the last ones away.
resize(1_500, 900)
open("Alternatives"); everythingIsNamed("Alternatives"); picture("alternatives")
for name in ["All paid", "Free", "Within ₹4,954"] { use(name) }
for name in ["Sort by a month", "Sort by you save", "Sort by plan"] { use(name, until: { value(name, "Button") == "Sorted" }) }
for plan in ["Claude Pro, ", "Copilot Pro+, "] { use(plan) }; picture("alternatives-plan")
point(at: "Credits would have", 0.9, 0.5, "the replay names the day under the pointer") { shows("of the month's allowance used so far") }; picture("alternatives-replay")
use("Double", until: { value("Workload", "Slider") == "2" }); use("Current", until: { value("Workload", "Slider") == "1" })
use("Features"); picture("alternatives-features"); use("Advice"); picture("alternatives-advice"); use("Compare")

print("— Market Watch")
open("Market Watch"); everythingIsNamed("Market Watch"); picture("market")
use("Add provider", until: { find("Cancel", "Button") != nil }); everythingIsNamed("Adding a provider"); use("Cancel", until: { find("Cancel", "Button") == nil })
use("Watch another page", until: { find("Cancel", "Button") != nil }); use("Cancel", until: { find("Cancel", "Button") == nil })
use("See why", until: { find("Alternatives", "Heading") != nil })

print("— Settings")
open("Settings"); everythingIsNamed("Settings"); picture("settings")
use("Dark", until: { brightness() < 0.25 }); picture("settings-dark"); use("Light", until: { brightness() > 0.85 })
let limit = "Show Claude's tightest limit in the menu bar", was = value(limit, "CheckBox")
use(limit, "CheckBox", until: { value(limit, "CheckBox") != was })
if let budget = reveal("Budget a month", "TextField") {
    click(at: budget.middle); wait(0.2); key(0, .maskCommand); type("3000"); key(36); wait(0.4); picture("settings-budget")
    check("the budget field takes what is typed") { value("Budget a month", "TextField") == "3,000" }
    open("Overview"); check("a typed budget changes the question and the answer") { shows("for ₹3,000 a month or less?") && !shows("Yes. Sample Plan") }
    picture("overview-smaller-budget")
}

print("— Menu bar")
if let close = screen.first(where: { $0.subrole == "AXCloseButton" }) { click(at: close.middle) }
check("the app stays when its window closes") { screen.isEmpty && process.isRunning }
clickMenuBar(); check("the menu bar panel opens") { find("Open Agent ROI", "Button") != nil }; everythingIsNamed("Menu bar"); picture("menubar")
use("Open Agent ROI", until: { find("Agent ROI", "Window") != nil && find("Open Agent ROI", "Button") == nil })
clickMenuBar(); check("one click opens it again") { find("Open Agent ROI", "Button") != nil }
use("Settings", "Button", "opens from the menu bar", until: { find("Settings", "Heading") != nil })
clickMenuBar(); if let power = find("Quit Agent ROI", "Button") { click(at: power.middle) }; check("quits from the menu bar", within: 6) { !process.isRunning }

// MARK: A real account with made-up Claude Code sessions

print("— First start")
let settings = claude.appendingPathComponent("settings.json"), original = Data("{\n  \"model\" : \"sonnet\",\n  \"statusLine\" : { \"type\" : \"command\", \"command\" : \"echo my own line\", \"padding\" : 1 }\n}\n".utf8)
try original.write(to: settings)
var lines = ""
for day in 0..<28 { for turn in 0..<6 {
    let time = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(day) * 86_400 - Double(turn) * 900 - 120))
    // Claude Code writes the same reply more than once. It may count only once.
    let reply = "{\"type\":\"assistant\",\"timestamp\":\"\(time)\",\"sessionId\":\"s\(day)\",\"requestId\":\"r\(day)-\(turn)\",\"message\":{\"id\":\"m\(day)-\(turn)\",\"model\":\"claude-sonnet-5\",\"usage\":{\"input_tokens\":1000,\"output_tokens\":2000,\"cache_creation_input_tokens\":0,\"cache_read_input_tokens\":7000}}}\n"
    lines += reply + reply
} }
try Data(lines.utf8).write(to: claude.appendingPathComponent("projects/work/s.jsonl"))
start([])
check("asks what you pay first") { shows("What do you pay for AI") }; everythingIsNamed("First start"); picture("start-1")
use("Continue", until: { shows("Which subscriptions make up the ₹4,300?") }); everythingIsNamed("Splitting the amount"); picture("start-2")
use("Continue", until: { shows("Where should usage come from?") })
use("Claude Code usage", "CheckBox", until: { value("Claude Code usage", "CheckBox") == "1" })
use("Claude limits", "CheckBox", until: { value("Claude limits", "CheckBox") == "1" }); picture("start-3")
use("Continue", until: { shows("What must a replacement do?") }); picture("start-4")
use("See the answer", until: { find("Right now", "Heading") != nil })
open("Usage"); check("counts each reply once: 1.68M tokens", within: 15) { shows("1.68M") }; picture("account-usage")

print("— Claude's limits")
struct Line: Decodable { struct Command: Decodable { var command: String }; var statusLine: Command }
let command = (try? JSONDecoder().decode(Line.self, from: Data(contentsOf: settings)))?.statusLine.command ?? ""
check("the status line is added to Claude Code's settings") { command.contains("agentroi-statusline") }
let reset = Int(Date().timeIntervalSince1970) + 5_000
let shell = Process(), output = Pipe(), input = Pipe()
shell.executableURL = URL(fileURLWithPath: "/bin/sh"); shell.arguments = ["-c", command]; shell.standardInput = input; shell.standardOutput = output
shell.environment = ProcessInfo.processInfo.environment.merging(["AGENTROI_SUPPORT_DIR": support.path, "CLAUDE_CONFIG_DIR": claude.path]) { $1 }
try? shell.run(); try? input.fileHandleForWriting.write(contentsOf: Data("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":93,\"resets_at\":\(reset)},\"seven_day\":{\"used_percentage\":41,\"resets_at\":\(reset + 200_000)}}}".utf8)); try? input.fileHandleForWriting.close(); shell.waitUntilExit()
let shown = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
check("your own status line still shows") { shown.contains("my own line") }
open("Overview"); use("Sync", "Button", "picks up the new limit", until: { shows("93%") }); picture("account-overview")
check("warns about the limit", within: 5) { find("1 new alert", "Button") != nil || shows("new alerts") }

print("— Live prices")
open("Market Watch"); if let button = find("Check now", "Button"), button.isEnabled { click(at: button.middle) }
check("finishes checking the official pages", within: 90) { shows("Official pages last checked") && find("Check now", "Button")?.isEnabled == true }; picture("account-market")
// Which pages answer depends on the network, so this is shown and not judged.
print("   ", screen.flatMap(\.labels).first { $0.contains("sources checked") || $0.contains("No source could be reached") } ?? "no notice about the sources")

print("— Undo")
open("Settings"); use("Claude limits", "CheckBox", until: { value("Claude limits", "CheckBox") == "0" })
check("Claude Code's settings are back, byte for byte") { (try? Data(contentsOf: settings)) == original }
quit()
start([]); check("remembers everything after a restart") { find("Right now", "Heading") != nil && !shows("What do you pay for AI") }
open("Usage"); check("still counts 1.68M tokens", within: 10) { shows("1.68M") }

print("— A small window")
resize(960, 600)
for name in ["Overview", "Usage", "Subscriptions", "Alternatives", "Market Watch", "Settings"] { open(name); picture("small-\(name.lowercased().replacingOccurrences(of: " ", with: "-"))") }
quit()

try? FileManager.default.removeItem(at: home)
print("\n\(passed) of \(passed + failed.count) checks passed")
if !failed.isEmpty { print(failed.map { "✗ " + $0 }.joined(separator: "\n")); exit(1) }
