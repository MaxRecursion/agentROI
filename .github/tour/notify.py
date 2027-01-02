"""Temporary, CI only: the app says what macOS did with its notification."""
p = "Sources/AgentROI/Platform/System.swift"; s = open(p).read()
def sub(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a[:90]); s = s.replace(a, b)
sub("        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))\n", """        let center = UNUserNotificationCenter.current()
        do { try await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)) } catch { print("ADD FAILED", error) }
        let settings = await center.notificationSettings(); print("SETTINGS alert", settings.alertSetting.rawValue, "style", settings.alertStyle.rawValue, "centre", settings.notificationCenterSetting.rawValue, "active", NSApp.isActive)
        for _ in 0..<6 { try? await Task.sleep(for: .seconds(1)); let there = await center.deliveredNotifications(); print("DELIVERED", there.map { "\\($0.request.content.title) | \\($0.request.content.body)" }); fflush(stdout) }
""")
sub("        completionHandler([.banner, .list])\n", "        print(\"WILL PRESENT\", notification.request.content.title); fflush(stdout); completionHandler([.banner, .list])\n")
sub("        completionHandler()\n", "        print(\"PRESSED\", response.notification.request.content.title); fflush(stdout); completionHandler()\n")
open(p, "w").write(s)
