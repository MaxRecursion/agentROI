import Foundation

/// One spelling per model, so "claude-opus-5-5-20260901", "Claude Opus 5.5" and "claude-opus-5.5" all match.
public enum ModelKey {
    public static func canonical(_ raw: String) -> String {
        var text = raw.lowercased()
        if let bracket = text.firstIndex(where: { $0 == "(" || $0 == "[" }) { text = String(text[..<bracket]) }
        if let slash = text.lastIndex(of: "/") { text = String(text[text.index(after: slash)...]) }
        var parts = text.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).map(String.init)
        if let last = parts.last, parts.count > 1, last == "latest" || (last.count == 8 && last.allSatisfy(\.isNumber)) { parts.removeLast() }
        // "opus-5-5" means version 5.5: join neighbouring one- or two-digit numbers.
        var joined: [String] = []
        for part in parts {
            if part.count <= 2, part.allSatisfy(\.isNumber), let last = joined.last, last.count <= 2, !last.isEmpty, last.allSatisfy(\.isNumber) {
                joined[joined.count - 1] = last + "." + part
            } else { joined.append(part) }
        }
        return joined.joined(separator: "-")
    }

    public static func display(_ key: String) -> String {
        key.split(separator: "-").map { part in
            part == "gpt" ? "GPT" : part == "glm" ? "GLM" : part.first?.isNumber == true ? String(part) : part.prefix(1).uppercased() + part.dropFirst()
        }.joined(separator: " ").replacingOccurrences(of: "GPT ", with: "GPT-")
    }

    public enum Vendor: String, Codable, Sendable { case anthropic, openAI, google, xAI, other }
    public static func vendor(_ key: String) -> Vendor {
        if key.hasPrefix("claude") || key.contains("opus") || key.contains("sonnet") || key.contains("haiku") || key.contains("fable") { return .anthropic }
        if key.hasPrefix("gpt") || key.contains("codex") || key.hasPrefix("o3") || key.hasPrefix("o4") { return .openAI }
        if key.hasPrefix("gemini") { return .google }
        if key.hasPrefix("grok") || key.hasPrefix("composer") { return .xAI }
        return .other
    }
}
