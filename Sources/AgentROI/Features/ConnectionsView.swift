import AgentROICore
import SwiftUI

/// What each source reads, where it stands and how complete its data is.
struct ConnectionList: View {
    @Environment(AppModel.self) private var model
    var showsHeader = true
    @State private var addsCopilot = false
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            if showsHeader { SectionHeader("Connections", "Every source is off until you turn it on. Agent ROI never reads your browser, your saved logins or your prompts.") }
            VStack(spacing: 0) {
                ForEach(Array(Connection.allCases.enumerated()), id: \.element) { index, item in
                    if index > 0 { Hairline() }
                    ConnectionRow(item: item, addsCopilot: $addsCopilot)
                }
            }
            .panel(padding: 6)
            Text("Google AI and most other providers don't publish personal coding usage, so only their price can be tracked.").font(.small).foregroundStyle(Ink.tertiary)
        }
        .sheet(isPresented: $addsCopilot) { CopilotConnect() }
    }
}

extension Connection {
    var title: String {
        switch self {
        case .claudeUsage: "Claude Code usage"
        case .claudeLimits: "Claude limits"
        case .copilot: "Copilot credits"
        case .codex: "Codex limits and usage"
        case .cursor: "Cursor usage"
        }
    }
    var source: String {
        switch self {
        case .claudeUsage: "Session files on this Mac"
        case .claudeLimits: "Claude Code's status line"
        case .copilot: "GitHub's billing API"
        case .codex: "The codex command on this Mac"
        case .cursor: "Usage CSV you export"
        }
    }
    var explanation: String {
        switch self {
        case .claudeUsage: "Reads token counts, model names and times from Claude Code's session files. Prompts, replies and code are skipped and never stored."
        case .claudeLimits: "Adds a small command to Claude Code's status line that notes your 5-hour and weekly percentages. A status line you already use keeps working, and turning this off puts your settings back."
        case .copilot: "Uses a GitHub token that can only read your plan and billing. It stays in your Keychain."
        case .codex: "Asks Codex for your weekly limit and daily token totals. Codex uses its own sign-in, which Agent ROI never sees."
        case .cursor: "Cursor has no usage API for personal accounts. Export the CSV from its usage page, then drop it on Subscriptions or choose a folder to watch."
        }
    }
}

private struct ConnectionRow: View {
    @Environment(AppModel.self) private var model
    var item: Connection
    @Binding var addsCopilot: Bool

    private var status: ConnectionStatus { model.connections[item] ?? ConnectionStatus() }
    private var isBusy: Bool {
        switch item { case .claudeUsage: model.busy.contains(.claudeUsage); case .claudeLimits: false; case .copilot: model.busy.contains(.copilot); case .codex: model.busy.contains(.codex); case .cursor: model.busy.contains(.watchedFolder) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Gap.m) {
            ProviderMark(provider: model.descriptor(item.provider), size: 32)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: Gap.s) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                    if status.state != .off { BasisTag(basis: .observed) }
                }
                Text(item.explanation).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 560, alignment: .leading)
                if status.state != .off || status.message != nil { facts }
            }
            Spacer(minLength: Gap.m)
            if isBusy { ProgressView().controlSize(.small) }
            controls
        }
        .padding(Gap.m)
    }

    private var facts: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: status.state == .failed ? "exclamationmark.triangle.fill" : status.state == .ok ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 10)).foregroundStyle(status.state == .failed ? Ink.amber : status.state == .ok ? Ink.mint : Ink.tertiary)
            Text(line).font(.small).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 1)
    }
    private var line: String {
        var parts = [item.source]
        if let last = status.lastSuccess { parts.append("synced \(When.ago(last))") }
        if item != .claudeLimits, let days = model.dashboard?.evaluator.profile.workload(item.provider)?.observedDays, status.state == .ok { parts.append(days >= 30 ? "complete for 30 days" : "\(days) of 30 days measured") }
        let facts = parts.joined(separator: ", ") + "."
        guard let message = status.message else { return facts }
        return message + (message.hasSuffix(".") ? " " : ". ") + facts
    }

    @ViewBuilder private var controls: some View {
        switch item {
        case .claudeUsage:
            VStack(alignment: .trailing, spacing: Gap.s) {
                toggle(model.preferences.claudeEnabled) { model.setClaudeUsage($0) }
                Button("Choose folder…") { if let url = Files.chooseFolder("Choose the folder that holds Claude Code's projects") { model.edit { $0.claudeFolder = url.path }; model.setClaudeUsage(true) } }.buttonStyle(QuietButtonStyle())
            }
        case .claudeLimits: toggle(status.state != .off) { model.setClaudeLimits($0) }
        case .codex:
            VStack(alignment: .trailing, spacing: Gap.s) {
                toggle(model.preferences.codexEnabled) { model.setCodex($0) }
                if status.state == .failed { Button("Find codex…") { if let url = Files.chooseFile("Choose the codex command") { model.edit { $0.codexPath = url.path }; model.setCodex(true) } }.buttonStyle(QuietButtonStyle()) }
            }
        case .copilot:
            VStack(alignment: .trailing, spacing: Gap.s) {
                Button(model.preferences.copilotEnabled ? "Disconnect" : "Connect…") { if model.preferences.copilotEnabled { model.disconnectCopilot() } else { addsCopilot = true } }.buttonStyle(QuietButtonStyle(tint: model.preferences.copilotEnabled ? Ink.text : Ink.blue))
                Button("Import report…") { model.chooseCSV() }.buttonStyle(QuietButtonStyle())
            }
        case .cursor:
            VStack(alignment: .trailing, spacing: Gap.s) {
                Button("Import CSV…") { model.chooseCSV() }.buttonStyle(QuietButtonStyle(tint: Ink.blue))
                if let folder = model.preferences.watchedFolder {
                    Button("Stop watching \(URL(fileURLWithPath: folder).lastPathComponent)") { model.setWatchedFolder(nil) }.buttonStyle(QuietButtonStyle())
                } else {
                    Button("Watch a folder…") { if let url = Files.chooseFolder("New CSV files in this folder are imported automatically") { model.setWatchedFolder(url) } }.buttonStyle(QuietButtonStyle())
                }
            }
        }
    }
    private func toggle(_ value: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(item.title, isOn: Binding(get: { value }, set: set)).labelsHidden().toggleStyle(.switch).disabled(model.isDemo)
    }
}

struct CopilotConnect: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var isChecking = false
    @State private var problem: String?
    private let page = URL(string: "https://github.com/settings/personal-access-tokens/new")!
    var body: some View {
        EditorFrame(title: "Connect Copilot", problem: problem, canSave: !token.isEmpty && !isChecking, save: connect) {
            VStack(alignment: .leading, spacing: Gap.m) {
                step(1, "Open GitHub's token page and give the token a name and an expiry date.")
                Link("Open GitHub", destination: page).buttonStyle(QuietButtonStyle(tint: Ink.blue)).padding(.leading, 28)
                step(2, "Under Account permissions, set Plan to Read-only. Leave repository access at Public repositories and everything else off.")
                step(3, "Generate the token and paste it here.")
                SecureField("Token", text: $token, prompt: Text("github_pat_…")).textFieldStyle(.roundedBorder).labelsHidden().accessibilityLabel("GitHub token").padding(.leading, 28)
                Text("If your employer pays for Copilot, GitHub keeps its usage with them. Use Import report instead.").font(.small).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .overlay(alignment: .bottomLeading) { if isChecking { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking with GitHub").font(.note).foregroundStyle(Ink.secondary) }.padding(Gap.l + 6) } }
    }
    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Gap.s) {
            Text("\(number)").font(.figure(11)).foregroundStyle(Ink.text).frame(width: 20, height: 20).background(Ink.text.opacity(0.08), in: Circle())
            Text(text).font(.system(size: 13)).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func connect() {
        isChecking = true; problem = nil
        Task {
            if await model.connectCopilot(token: token) { token = ""; dismiss() } else { problem = model.connections[.copilot]?.message }
            isChecking = false
        }
    }
}
