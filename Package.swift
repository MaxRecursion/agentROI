// swift-tools-version: 6.0
import PackageDescription

// Apple's Foundation marks fewer types as Sendable than the open-source one. The strict Swift 6 checks therefore
// run on Linux, and the Mac build uses Swift 5 rules.
#if os(macOS)
let language: [SwiftSetting] = [.swiftLanguageMode(.v5)]
#else
let language: [SwiftSetting] = []
#endif

var targets: [Target] = [
    // Everything that can be reasoned about without a UI. Foundation only, so it also builds and tests on Linux.
    .target(name: "AgentROICore", swiftSettings: language),
    // Tiny, short-lived command Claude Code runs as its status line (opt-in). Bundled inside the .app.
    .executableTarget(name: "agentroi-statusline", dependencies: ["AgentROICore"], path: "Sources/StatusLineHelper", swiftSettings: language),
    // Developer tool: exercises live pricing discovery and local usage parsing from a terminal.
    .executableTarget(name: "agentroi-probe", dependencies: ["AgentROICore"], path: "Sources/Probe", swiftSettings: language),
    .testTarget(name: "AgentROICoreTests", dependencies: ["AgentROICore"], swiftSettings: language),
]

#if os(macOS)
targets.append(.executableTarget(name: "AgentROI", dependencies: ["AgentROICore"], swiftSettings: language))
targets.append(.testTarget(name: "AgentROITests", dependencies: ["AgentROI", "agentroi-statusline"], swiftSettings: language))
#endif

let package = Package(name: "AgentROI", platforms: [.macOS(.v15)], targets: targets)
