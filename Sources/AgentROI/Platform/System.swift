import AgentROICore
import AppKit
import ServiceManagement
import UserNotifications

/// Moves everything the app keeps to another folder and another Keychain entry. Tests set it, so they can never reach a real account.
enum Isolation {
    static let folder = ProcessInfo.processInfo.environment["AGENTROI_SUPPORT_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
}

/// Local notifications only. Permission is requested when the person turns alerts on, never at launch.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// Notifications need a real app bundle; running the bare executable would crash the system API.
    static let isAvailable = Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    var onOpen: ((AlertKind) -> Void)?

    func activate() { if Self.isAvailable { UNUserNotificationCenter.current().delegate = self } }

    /// macOS asks once. After a no, only System Settings can turn notifications on.
    enum Access { case allowed, notAsked, off }

    func access() async -> Access {
        guard Self.isAvailable else { return .off }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional: return .allowed
        case .notDetermined: return .notAsked
        default: return .off
        }
    }
    /// Asks the first time, and opens System Settings once macOS won't ask again.
    func allow() async -> Access {
        switch await access() {
        case .allowed: return .allowed
        case .notAsked: _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); return await access()
        case .off: SystemSettings.openNotifications(); return .off
        }
    }
    func send(_ alert: Alert) async {
        guard Self.isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title; content.body = alert.body; content.threadIdentifier = alert.kind.rawValue
        content.userInfo = ["kind": alert.kind.rawValue]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let kind = (response.notification.request.content.userInfo["kind"] as? String).flatMap(AlertKind.init(rawValue:))
        Task { @MainActor in if let kind { self.onOpen?(kind) } }
        completionHandler()
    }
}

/// Another process keeps the login items and can take a moment to answer, so the main thread never waits for it.
enum LoginItem {
    /// `needsApproval` is registered, but switched off by the person in System Settings.
    enum State: Sendable { case off, on, needsApproval }
    static func state() async -> State { await Task.detached { read() }.value }
    static func set(_ on: Bool) async throws -> State { try await Task.detached { try write(on); return read() }.value }
    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }

    private static func read() -> State { switch SMAppService.mainApp.status { case .enabled: .on; case .requiresApproval: .needsApproval; default: .off } }
    private static func write(_ on: Bool) throws { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
}

enum Files {
    /// CSV files changed since the last look, oldest first.
    static func exports(in folder: URL, after date: Date) -> [(url: URL, modified: Date)] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "csv" }.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), let modified = values.contentModificationDate, modified > date, (values.fileSize ?? 0) < 200_000_000 else { return nil }
            return (url, modified)
        }.sorted { $0.1 < $1.1 }
    }
    @MainActor static func chooseFolder(_ prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.showsHiddenFiles = true; panel.prompt = "Choose"; panel.message = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
    @MainActor static func chooseFile(_ prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.showsHiddenFiles = true; panel.prompt = "Choose"; panel.message = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
    @MainActor static func save(_ data: Data, suggested name: String) throws -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name; panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try data.write(to: url, options: .atomic)
        return url
    }
}

@MainActor enum SystemSettings {
    static func openNotifications() { if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) } }
    static func reveal(_ folder: URL) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
}
