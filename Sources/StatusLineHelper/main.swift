import Foundation
import AgentROICore

// Claude Code runs this after each reply and pipes session JSON to stdin. It keeps the two documented limit
// percentages, then hands the untouched input to whatever status line was configured before. Nothing else is stored.
// Paths come from the environment so tests never touch real files.
let environment = ProcessInfo.processInfo.environment
let support = environment["AGENTROI_SUPPORT_DIR"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AgentROI")

let input = FileHandle.standardInput.readDataToEndOfFile()
let readings = RateLimitCapture.readings(from: input, now: Date())
try? QuotaLog(url: support.appendingPathComponent("claude-limits.jsonl")).append(readings)

let state = (try? Data(contentsOf: support.appendingPathComponent("statusline.json")))
    .flatMap { try? JSONDecoder().decode(StatusLineIntegration.State.self, from: $0) }

if let original = state?.originalCommand, !original.isEmpty {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", original]
    process.standardInput = pipe
    do {
        try process.run()
        signal(SIGPIPE, SIG_IGN)   // The original command may exit without reading everything.
        try? pipe.fileHandleForWriting.write(contentsOf: input)
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        exit(process.terminationStatus)
    } catch { exit(1) }
} else if !readings.isEmpty {
    let clock = LocalClock(timeZone: .current)
    print(readings.map { reading in
        let reset = reading.resetsAt.map { " · resets " + clock.format($0, reading.window == .fiveHour ? "h:mm a" : "EEE h a") } ?? ""
        return "\(reading.window.title) \(Int(reading.usedPercent.rounded()))%\(reset)"
    }.joined(separator: "   "))
}
