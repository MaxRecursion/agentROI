import AgentROICore
import SwiftUI

extension AlertKind {
    var symbol: String {
        switch self {
        case .betterPlan: "sparkles"
        case .savings: "indianrupeesign.circle"
        case .limit: "gauge.with.dots.needle.67percent"
        case .reset: "arrow.counterclockwise"
        case .underused: "moon.zzz"
        case .renewal: "calendar"
        case .price: "tag"
        }
    }
}

/// Everything sent as a notification is kept here too, so nothing is missed when notifications are off.
struct AlertsButton: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        let unseen = model.unseenAlerts
        if !model.alerts.isEmpty {
            Button { isOpen = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: unseen > 0 ? "bell.badge" : "bell").foregroundStyle(unseen > 0 ? Ink.blue : Ink.secondary).contentTransition(.symbolEffect(.replace))
                    Text(unseen > 0 ? "\(unseen) new \(unseen == 1 ? "alert" : "alerts")" : "Alerts").font(.small).foregroundStyle(unseen > 0 ? Ink.text : Ink.secondary).contentTransition(.numericText())
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isOpen, arrowEdge: .trailing) { AlertList { isOpen = false }.environment(model) }
            .onChange(of: isOpen) { _, open in if !open { model.markAlertsSeen() } }
        }
    }
}

struct AlertList: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Text("Alerts").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.text)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.alerts.prefix(20)) { alert in
                        Button { model.screen = AppModel.destination(alert.kind); close() } label: { row(alert) }.buttonStyle(.plain)
                        if alert.id != model.alerts.prefix(20).last?.id { Hairline() }
                    }
                }
            }
            .frame(maxHeight: 420)
            if model.notificationAccess == .notAsked {
                HStack(spacing: Gap.m) {
                    Text("Get these as notifications too?").font(.small).foregroundStyle(Ink.secondary)
                    Spacer(minLength: 0)
                    Button("Allow") { model.allowNotifications() }.buttonStyle(QuietButtonStyle(tint: Ink.blue))
                }
            }
        }
        .padding(Gap.l).frame(width: 360)
        .task { await model.checkNotificationAccess() }
    }

    private func row(_ alert: Alert) -> some View {
        HStack(alignment: .top, spacing: Gap.m) {
            Image(systemName: alert.kind.symbol).font(.system(size: 13)).foregroundStyle(alert.at > model.preferences.alertsSeenAt ?? .distantPast ? Ink.blue : Ink.tertiary).frame(width: 18).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
                Text(alert.body).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Text(When.ago(alert.at, now: model.now)).font(.small).foregroundStyle(Ink.tertiary)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading).padding(.vertical, 10).contentShape(Rectangle())
    }
}
