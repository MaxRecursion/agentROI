// Temporary: finds things in the running app by their accessibility label and uses them like a person would.
import AppKit
import ApplicationServices

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "display" {
    let id = CGMainDisplayID(), modes = (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode]) ?? []
    print("modes", Set(modes.map { "\($0.width)x\($0.height)" }).sorted())
    if let best = modes.filter({ $0.width <= 1920 && $0.height >= 900 }).max(by: { $0.width * $0.height < $1.width * $1.height }) { print("switch to", best.width, best.height, { () -> Int32 in var c: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, id, best, nil); return CGCompleteDisplayConfiguration(c, .forSession).rawValue }()) }
    exit(0)
}
guard let running = ProcessInfo.processInfo.environment["AX_PID"].flatMap({ Int32($0) }).flatMap({ NSRunningApplication(processIdentifier: $0) }) ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.agentroi.app").first else { print("not running"); exit(1) }
let root = AXUIElementCreateApplication(running.processIdentifier)
func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, name as CFString, &v); return v }
func text(_ e: AXUIElement, _ name: String) -> String { (get(e, name).map { "\($0)" } ?? "").replacingOccurrences(of: "\n", with: " ") }
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
func children(_ e: AXUIElement) -> [AXUIElement] { (get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func labels(_ e: AXUIElement) -> [String] { [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute].map { text(e, $0) }.filter { !$0.isEmpty } }
func walk(_ e: AXUIElement, _ depth: Int = 0, _ visit: (AXUIElement, Int) -> Bool) -> Bool {
    if !visit(e, depth) { return false }
    if depth < 60 { for c in children(e) where !walk(c, depth + 1, visit) { return false } }
    return true
}
func tops() -> [AXUIElement] { ((get(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []) }
func find(_ label: String, _ role: String? = nil) -> AXUIElement? {
    var exact: AXUIElement?, near: AXUIElement?
    for top in tops() { _ = walk(top) { e, _ in
        guard role == nil || text(e, kAXRoleAttribute) == role else { return true }
        let all = labels(e)
        if all.contains(label) { exact = e; return false }
        if near == nil, all.contains(where: { $0.hasPrefix(label) }) { near = e }
        return true
    }; if exact != nil { break } }
    return exact ?? near
}
func mouse(_ type: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(25_000) }
func click(_ p: CGPoint, counted: Bool = true) {
    mouse(.mouseMoved, p); usleep(80_000)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        if counted { e?.setIntegerValueField(.mouseEventClickState, value: 1) }
        e?.post(tap: .cghidEventTap); usleep(90_000)
    }
}

/// A click like the one of a real mouse: the pointer travels there first.
func hand(_ p: CGPoint) {
    let source = CGEventSource(stateID: .hidSystemState)
    for step in 0...6 { CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x - 12 + Double(step) * 2, y: p.y), mouseButton: .left)?.post(tap: .cghidEventTap); usleep(10_000) }
    for type in [CGEventType.leftMouseDown, .leftMouseUp] { let m = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left); m?.setIntegerValueField(.mouseEventClickState, value: 1); m?.post(tap: .cghidEventTap); usleep(50_000) }
}
switch arguments.first {
case "trust": print("trusted", AXIsProcessTrusted(), "windows", tops().count)
case "dump":
    for top in tops() { _ = walk(top) { e, d in
        let r = frame(e), l = labels(e)
        if l.isEmpty, ["AXButton", "AXPopUpButton", "AXSlider", "AXCheckBox", "AXTextField", "AXSwitch", "AXIncrementor"].contains(text(e, kAXRoleAttribute)) { print("NO LABEL", text(e, kAXRoleAttribute), "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))") }
        if !l.isEmpty || d < 2 { print(String(repeating: " ", count: min(d, 20)) + text(e, kAXRoleAttribute).replacingOccurrences(of: "AX", with: "") + " \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height)) " + l.joined(separator: " | ").prefix(150)) }
        return true
    } }
case "click", "press", "rawclick":
    guard let e = arguments.count > 2 ? find(arguments[1], arguments[2]) : find(arguments[1], "AXButton") ?? find(arguments[1], "AXCheckBox") ?? find(arguments[1]) else { print("no element \(arguments[1])"); exit(2) }
    let r = frame(e)
    if arguments[0] == "press" { print("press \(arguments[1]):", AXUIElementPerformAction(e, kAXPressAction as CFString).rawValue) } else { click(CGPoint(x: r.midX, y: r.midY), counted: arguments[0] == "click"); print("\(arguments[0]) \(arguments[1]) at \(Int(r.midX)),\(Int(r.midY))") }
case "at":
    // at <x> <y>: one click that asks the app nothing
    let n = arguments.dropFirst().compactMap(Double.init), source = CGEventSource(stateID: .hidSystemState)
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { let m = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: CGPoint(x: n[0], y: n[1]), mouseButton: .left); if type != .mouseMoved { m?.setIntegerValueField(.mouseEventClickState, value: 1) }; m?.post(tap: .cghidEventTap); usleep(40_000) }
case "drag":
    // drag <label> <from share> <to share>: slow enough to see every frame
    guard let e = find(arguments[1], "AXSlider") else { print("no slider"); exit(2) }
    let r = frame(e), a = Double(arguments[2])!, b = Double(arguments[3])!
    func at(_ t: Double) -> CGPoint { CGPoint(x: r.minX + 10 + (r.width - 20) * t, y: r.midY) }
    mouse(.mouseMoved, at(a)); mouse(.leftMouseDown, at(a))
    for i in 0...40 { mouse(.leftMouseDragged, at(a + (b - a) * Double(i) / 40)) }
    mouse(.leftMouseUp, at(b)); print("dragged, slider now", text(e, kAXValueAttribute))
case "fastdrag":
    // Like "drag", with as many steps a second as a real mouse sends
    guard let e = find(arguments[1], "AXSlider") else { print("no slider"); exit(2) }
    let r = frame(e), a = Double(arguments[2])!, b = Double(arguments[3])!
    func at(_ t: Double) -> CGPoint { CGPoint(x: r.minX + 10 + (r.width - 20) * t, y: r.midY) }
    func post(_ type: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
    post(.mouseMoved, at(a)); usleep(30_000); post(.leftMouseDown, at(a))
    for i in 0...150 { post(.leftMouseDragged, at(a + (b - a) * Double(i) / 150)); usleep(8_000) }
    post(.leftMouseUp, at(b)); print("dragged, slider now", text(e, kAXValueAttribute))
case "slide":
    // slide <x0> <x1> <y> <seconds>: a drag to and fro that asks the app nothing, so only the drag itself is measured
    let n = arguments.dropFirst().compactMap(Double.init)
    func send(_ type: CGEventType, _ x: Double) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: n[2]), mouseButton: .left)?.post(tap: .cghidEventTap) }
    send(.mouseMoved, n[0]); usleep(60_000); send(.leftMouseDown, n[0])
    let begun = Date(); while -begun.timeIntervalSinceNow < n[3] { let t = -begun.timeIntervalSinceNow.truncatingRemainder(dividingBy: 4) / 2; send(.leftMouseDragged, n[0] + (n[1] - n[0]) * (t < 1 ? t : 2 - t)); usleep(8_000) }
    send(.leftMouseUp, n[0])
case "wheel":
    // Over the middle of the window, down and up again
    let w = frame(tops()[0]); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: w.midX + 60, y: w.midY), mouseButton: .left)?.post(tap: .cghidEventTap); usleep(50_000)
    for way in [-1, 1] { for _ in 0..<90 { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(way * 9), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); usleep(8_000) } }
case "resize":
    if let w = tops().first { var p = CGPoint(x: 20, y: 40), s = CGSize(width: Double(arguments[1])!, height: Double(arguments[2])!); AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!); AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!) }
case "type": for c in arguments[1].unicodeScalars { var u = [UniChar(c.value)]; for down in [true, false] { let k = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); k?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); k?.post(tap: .cghidEventTap) }; usleep(20_000) }
case "key":
    // key <code> [cmd]
    for down in [true, false] { let k = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(Int(arguments[1])!), keyDown: down); if arguments.contains("cmd") { k?.flags = .maskCommand }; k?.post(tap: .cghidEventTap); usleep(20_000) }
case "menubar":
    guard let bar = get(root, "AXExtrasMenuBar"), let item = children(bar as! AXUIElement).first else { print("no menu bar item"); exit(2) }
    print("menu bar item:", labels(item), AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue)
case "menuclick":
    guard let bar = get(root, "AXExtrasMenuBar"), let item = children(bar as! AXUIElement).first else { print("no menu bar item"); exit(2) }
    let r = frame(item); hand(CGPoint(x: r.midX, y: r.midY)); print("clicked the menu bar item at", r)
case "colors":
    // colors <window picture> <name>: down the middle of the sidebar, at its top and lower down
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[1])), let image = NSBitmapImageRep(data: data) else { print("no picture"); exit(2) }
    let scale = Double(image.pixelsWide) / (tops().first.map { frame($0).width } ?? 1)
    func at(_ x: Double, _ y: Double) -> String { let c = image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB); return c.map { "\(Int($0.redComponent * 255)),\(Int($0.greenComponent * 255)),\(Int($0.blueComponent * 255))" } ?? "?" }
    print(arguments[2] + ":", [12.0, 24, 36, 44, 60, 300, 400].map { "y\(Int($0)) " + at(140, $0) }.joined(separator: "  "))
case "map":
    // map <label> <log> <margin>: which points in and around a control answer, row by row
    guard let e = find(arguments[1], "AXButton") else { print("no element \(arguments[1])"); exit(2) }
    let r = frame(e), margin = arguments.count > 3 ? Double(arguments[3])! : 0
    func fired() -> Int { ((try? String(contentsOfFile: arguments[2], encoding: .utf8)) ?? "").components(separatedBy: "FIRED").count }
    print("map of \(arguments[1])", r, "columns: 3 from the left, 24 from the left, middle, 3 from the right")
    for y in stride(from: 2 - margin, to: Double(r.height) + margin, by: margin > 0 ? 8 : 5) {
        var line = "  y\(Int(y)):"
        for x in [3.0, 24, Double(r.width) / 2, Double(r.width) - 3] { let before = fired(); hand(CGPoint(x: Double(r.minX) + x, y: Double(r.minY) + y)); usleep(100_000); line += fired() > before ? " ●" : " ·" }
        print(line)
    }
case "panel":
    // every window of the app, also panels that accessibility doesn't list
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    print(all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == running.processIdentifier }.map { "layer \($0[kCGWindowLayer as String] ?? "?") \(($0[kCGWindowBounds as String] as? [String: Any])?["Width"] ?? 0)×\(($0[kCGWindowBounds as String] as? [String: Any])?["Height"] ?? 0)" }.joined(separator: ", "))
case "has":
    print(find(arguments[1], "AXButton") == nil ? "no" : "yes")
case "handclick":
    guard let e = find(arguments[1], nil) else { print("no element \(arguments[1])"); exit(2) }
    let r = frame(e), source = CGEventSource(stateID: .hidSystemState)
    // centre, on the first line of text, or just inside the left edge
    let p = arguments.count > 2 && arguments[2] == "text" ? CGPoint(x: r.minX + 24, y: r.minY + 14) : arguments.count > 2 && arguments[2] == "edge" ? CGPoint(x: r.minX + 4, y: r.midY) : CGPoint(x: r.midX, y: r.midY)
    for step in 0...8 { CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x - 16 + Double(step) * 2, y: p.y), mouseButton: .left)?.post(tap: .cghidEventTap); usleep(15_000) }
    for type in [CGEventType.leftMouseDown, .leftMouseUp] { let m = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left); m?.setIntegerValueField(.mouseEventClickState, value: 1); m?.setIntegerValueField(.mouseEventNumber, value: 4_242); m?.setDoubleValueField(.mouseEventPressure, value: type == .leftMouseDown ? 1 : 0); m?.post(tap: .cghidEventTap); usleep(110_000) }
    print("handclick \(arguments[1]) at \(Int(p.x)),\(Int(p.y))")
case "selected":
    for top in tops() { _ = walk(top) { e, _ in if text(e, kAXRoleAttribute) == "AXRow" { var name = ""; _ = walk(e) { c, _ in if text(c, kAXRoleAttribute) == "AXStaticText" { name = text(c, kAXValueAttribute); return false }; return true }; print("   row", name, "selected", text(e, kAXSelectedAttribute)) }; return true } }
case "front":
    print("   app active \(running.isActive), frontmost \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none");", tops().map { "window \"\(text($0, kAXTitleAttribute))\" main \(text($0, kAXMainAttribute)) focused \(text($0, kAXFocusedAttribute))" }.joined(separator: ", "))
case "state": for top in tops() { _ = walk(top) { e, _ in let l = labels(e).joined(); if l.hasPrefix("Replacing ") || l.hasPrefix("You pay ₹") { print("   merger says:", l.components(separatedBy: " with ").last!.prefix(110)); return false }; return true } }
case "window":
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    print(all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == running.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowNumber as String] as? Int }.first ?? 0)
case "size":
    if let w = tops().first { var s = CGSize(width: Double(arguments[1])!, height: Double(arguments[2])!); AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!); usleep(600_000); print("window is now", frame(w)) }
case "tree":
    // tree <action>: every element with its actions; performs the first action whose name contains <action>
    var done = false
    for top in tops() + children(root) { _ = walk(top) { e, d in
        var names: CFArray?; AXUIElementCopyActionNames(e, &names); let all = (names as? [String]) ?? []
        print(String(repeating: " ", count: min(d, 12)) + text(e, kAXRoleAttribute), text(e, kAXSubroleAttribute), labels(e).joined(separator: " | ").prefix(120), all.map { $0.replacingOccurrences(of: "\n", with: " ") })
        if !done, arguments.count > 1, let hit = all.first(where: { $0 == arguments[1] || $0.hasPrefix("Name:\(arguments[1])\n") }) { done = true; print("   perform", hit.prefix(40), AXUIElementPerformAction(e, hit as CFString).rawValue) }
        return true
    } }
case "banner":
    // banner <text>: presses the notification that mentions it
    var pressed = false
    for top in tops() + children(root) { _ = walk(top) { e, _ in
        if !pressed, text(e, kAXSubroleAttribute).hasPrefix("AXNotificationCenter"), labels(e).joined(separator: " ").contains(arguments[1]) { pressed = true; print("banner:", labels(e).joined(separator: " | ").prefix(200), "press", AXUIElementPerformAction(e, kAXPressAction as CFString).rawValue) }
        return !pressed
    } }
    if !pressed { print("no banner about", arguments[1]) }
case "focus": running.activate(); usleep(300_000)
default: print("?")
}
