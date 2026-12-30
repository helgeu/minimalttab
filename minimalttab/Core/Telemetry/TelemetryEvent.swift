import Foundation

/// One telemetry event. No case carries a `String` or `Substring`: see
/// `docs/OBSERVABILITY.md`, "Privacy by type".
enum TelemetryEvent: Equatable, Sendable {
  case cacheStarted(apps: Count)
  case cacheSnapshot(total: Count, apps: Count, perApp: [PidCount], untracked: [Pid])
  case cacheGap(gaps: [PidGap])
  case appLaunched(pid: Pid, app: AppName)
  case appTerminated(pid: Pid, total: Count)
  case axRead(pid: Pid, app: AppName, windows: Count, ms: Milliseconds)
  case axReadFailed(pid: Pid, app: AppName, code: AXCode, attempt: Attempt)
  case axRoleReadFailed(pid: Pid, app: AppName, window: WindowRef, code: AXCode, count: Count)
  case axSubscribeFailed(pid: Pid, notification: AXNotificationName, code: AXCode)
  case axUnresponsive(pid: Pid, code: AXCode)
  case axResponsive(pid: Pid)
  case panelShown(raw: Count, listed: Count, step: Int, visible: Count)

  var name: String {
    switch self {
    case .cacheStarted: "cache.started"
    case .cacheSnapshot: "cache.snapshot"
    case .cacheGap: "cache.gap"
    case .appLaunched: "app.launched"
    case .appTerminated: "app.terminated"
    case .axRead: "ax.read"
    case .axReadFailed: "ax.read.failed"
    case .axRoleReadFailed: "ax.role.failed"
    case .axSubscribeFailed: "ax.subscribe.failed"
    case .axUnresponsive: "ax.unresponsive"
    case .axResponsive: "ax.responsive"
    case .panelShown: "panel.shown"
    }
  }

  var level: TelemetryLevel {
    switch self {
    case .cacheGap: .debug
    case .appLaunched, .appTerminated: .info
    default: .notice
    }
  }

  var fields: [(key: String, value: String)] {
    switch self {
    case .cacheStarted(let apps):
      [("apps", "\(apps.value)")]
    case .cacheSnapshot(let total, let apps, let perApp, let untracked):
      [
        ("total", "\(total.value)"), ("apps", "\(apps.value)"),
        ("per_app", list(perApp.map { "\($0.pid.value):\($0.count.value)" })),
        ("untracked", list(untracked.map { "\($0.value)" })),
      ]
    case .cacheGap(let gaps):
      [("gaps", list(gaps.map { "\($0.pid.value):\($0.windowServer.value)/\($0.cached.value)" }))]
    case .appLaunched(let pid, let app):
      [("pid", "\(pid.value)"), ("app", app.token)]
    case .appTerminated(let pid, let total):
      [("pid", "\(pid.value)"), ("total", "\(total.value)")]
    case .axRead(let pid, let app, let windows, let ms):
      [
        ("pid", "\(pid.value)"), ("app", app.token), ("windows", "\(windows.value)"),
        ("ms", "\(ms.value)"),
      ]
    case .axReadFailed(let pid, let app, let code, let attempt):
      [
        ("pid", "\(pid.value)"), ("app", app.token), ("code", "\(code.value)"),
        ("attempt", "\(attempt.value)"),
      ]
    case .axRoleReadFailed(let pid, let app, let window, let code, let count):
      [
        ("pid", "\(pid.value)"), ("app", app.token), ("window", "\(window.value)"),
        ("code", "\(code.value)"), ("count", "\(count.value)"),
      ]
    case .axSubscribeFailed(let pid, let notification, let code):
      [
        ("pid", "\(pid.value)"), ("notification", notification.rawValue),
        ("code", "\(code.value)"),
      ]
    case .axUnresponsive(let pid, let code):
      [("pid", "\(pid.value)"), ("code", "\(code.value)")]
    case .axResponsive(let pid):
      [("pid", "\(pid.value)")]
    case .panelShown(let raw, let listed, let step, let visible):
      [
        ("raw", "\(raw.value)"), ("listed", "\(listed.value)"), ("step", "\(step)"),
        ("visible", "\(visible.value)"),
      ]
    }
  }

  /// `evt=<name> key=value ...`. `TelemetryRecord.parse(message:)` reads it back.
  var message: String {
    (["evt=\(name)"] + fields.map { "\($0.key)=\($0.value)" }).joined(separator: " ")
  }
}

private func list(_ items: [String]) -> String {
  items.isEmpty ? "-" : items.joined(separator: ",")
}
