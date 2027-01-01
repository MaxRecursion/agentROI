// Temporary: finds things in the running app by their accessibility label and uses them like a person would.
import AppKit
import ApplicationServices

let arguments = Array(CommandLine.arguments.dropFirst())
guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.agentroi.app").first else { print("not running"); exit(1) }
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
func click(_ p: CGPoint) { mouse(.mouseMoved, p); mouse(.leftMouseDown, p); mouse(.leftMouseUp, p) }

switch arguments.first {
case "trust": print("trusted", AXIsProcessTrusted(), "windows", tops().count)
case "dump":
    for top in tops() { _ = walk(top) { e, d in
        let r = frame(e), l = labels(e)
        if !l.isEmpty || d < 2 { print(String(repeating: " ", count: min(d, 20)) + text(e, kAXRoleAttribute).replacingOccurrences(of: "AX", with: "") + " \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height)) " + l.joined(separator: " | ").prefix(150)) }
        return true
    } }
case "click", "press":
    guard let e = find(arguments[1], arguments.count > 2 ? arguments[2] : nil) else { print("no element \(arguments[1])"); exit(2) }
    let r = frame(e)
    if arguments[0] == "press" { print("press \(arguments[1]):", AXUIElementPerformAction(e, kAXPressAction as CFString).rawValue) } else { click(CGPoint(x: r.midX, y: r.midY)); print("click \(arguments[1]) at \(Int(r.midX)),\(Int(r.midY))") }
case "drag":
    // drag <label> <from share> <to share>: slow enough to see every frame
    guard let e = find(arguments[1], "AXSlider") else { print("no slider"); exit(2) }
    let r = frame(e), a = Double(arguments[2])!, b = Double(arguments[3])!
    func at(_ t: Double) -> CGPoint { CGPoint(x: r.minX + 10 + (r.width - 20) * t, y: r.midY) }
    mouse(.mouseMoved, at(a)); mouse(.leftMouseDown, at(a))
    for i in 0...40 { mouse(.leftMouseDragged, at(a + (b - a) * Double(i) / 40)) }
    mouse(.leftMouseUp, at(b)); print("dragged, slider now", text(e, kAXValueAttribute))
case "type": for c in arguments[1].unicodeScalars { var u = [UniChar(c.value)]; for down in [true, false] { let k = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); k?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); k?.post(tap: .cghidEventTap) }; usleep(20_000) }
case "key":
    // key <code> [cmd]
    for down in [true, false] { let k = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(Int(arguments[1])!), keyDown: down); if arguments.contains("cmd") { k?.flags = .maskCommand }; k?.post(tap: .cghidEventTap); usleep(20_000) }
case "menubar":
    guard let bar = get(root, "AXExtrasMenuBar"), let item = children(bar as! AXUIElement).first else { print("no menu bar item"); exit(2) }
    print("menu bar item:", labels(item), AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue)
case "focus": running.activate(); usleep(300_000)
default: print("?")
}
