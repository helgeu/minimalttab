import Foundation

/// One telemetry event. No case carries a `String` or `Substring`: see
/// `docs/OBSERVABILITY.md`, "Privacy by type".
enum TelemetryEvent: Equatable, Sendable {
  case appStarted(version: AppVersion, build: AppVersion, macos: AppVersion)
  case cacheStarted(apps: Count)
  case cacheSnapshot(total: Count, apps: Count, perApp: [PidCount], untracked: [Pid])
  case cacheGap(gaps: [PidGap])
  case appLaunched(pid: Pid, app: AppName)
  case appTerminated(pid: Pid, total: Count)
  case axRead(pid: Pid, app: AppName, windows: Count, duration: Milliseconds)
  case axReadFailed(pid: Pid, app: AppName, code: AXCode, attempt: Attempt)
  case axRoleReadFailed(pid: Pid, app: AppName, window: WindowRef, code: AXCode, count: Count)
  case axAttributeReadFailed(
    pid: Pid, app: AppName, window: WindowRef, attribute: WindowAttribute, code: AXCode,
    count: Count)
  case axSubscribeFailed(pid: Pid, notification: AXNotificationName, code: AXCode)
  case axUnresponsive(pid: Pid, code: AXCode)
  case axResponsive(pid: Pid)
  case axNotified(pid: Pid, notification: AXNotificationName)
  case panelShown(raw: Count, listed: Count, step: Int, visible: Count)
  case cacheChange(total: Count)
  case cacheSeeded(onScreen: Count, numbers: WindowNumberSupport)
  case spaceChanged(apps: Count)
  case hiddenScan(pids: Count, windows: Count, duration: Milliseconds)
  case hiddenFocus(pid: Pid, outcome: HiddenFocusResult, attempt: Count)
  case tapCreated
  case tapFailed
  case tapDisabled(reason: TapDisabledReason)
  case tapStopped
  case hotkeyEffect(SwitcherEffect)
  case switchEnd(outcome: SwitchOutcome, duration: Milliseconds)
  case focus(pid: Pid, steps: Count)
  case focusObserved(pid: Pid)
  case focusTargetGone(pid: Pid)
  case unminimizeWait(
    pid: Pid, subscribed: Bool, outcome: UnminimizeOutcome, duration: Milliseconds)
  case permissionChanged(allowed: Bool)
  case settingsOpenFailed
  case loginItemFailed(code: ErrorCode)
  case updateDisabled(reason: UpdateDisabledReason)
  case updateCheck
  case updateFound(version: AppVersion)
  case updateNone
  case updateFailed(code: ErrorCode)
  case statusIconFallback

  /// Every event name. `TelemetryTests` checks that it equals the names of all cases.
  static let names: Set<String> = [
    "app.started", "cache.started", "cache.snapshot", "cache.gap", "app.launched",
    "app.terminated", "ax.read", "ax.read.failed", "ax.role.failed", "ax.attr.failed",
    "ax.subscribe.failed", "ax.unresponsive", "ax.responsive", "ax.notified", "panel.shown",
    "cache.change",
    "cache.seeded",
    "space.changed", "hidden.scan", "hidden.focus", "tap.created", "tap.failed", "tap.disabled",
    "tap.stopped",
    "hotkey.effect", "switch.end", "focus", "focus.observed", "focus.target.gone",
    "focus.unminimize",
    "permission.changed", "settings.open.failed", "login.item.failed", "update.disabled",
    "update.check", "update.found", "update.none", "update.failed", "status.icon.fallback",
  ]

  var name: String {
    switch self {
    case .appStarted: "app.started"
    case .cacheStarted: "cache.started"
    case .cacheSnapshot: "cache.snapshot"
    case .cacheGap: "cache.gap"
    case .appLaunched: "app.launched"
    case .appTerminated: "app.terminated"
    case .axRead: "ax.read"
    case .axReadFailed: "ax.read.failed"
    case .axRoleReadFailed: "ax.role.failed"
    case .axAttributeReadFailed: "ax.attr.failed"
    case .axSubscribeFailed: "ax.subscribe.failed"
    case .axUnresponsive: "ax.unresponsive"
    case .axResponsive: "ax.responsive"
    case .axNotified: "ax.notified"
    case .panelShown: "panel.shown"
    case .cacheChange: "cache.change"
    case .cacheSeeded: "cache.seeded"
    case .spaceChanged: "space.changed"
    case .hiddenScan: "hidden.scan"
    case .hiddenFocus: "hidden.focus"
    case .tapCreated: "tap.created"
    case .tapFailed: "tap.failed"
    case .tapDisabled: "tap.disabled"
    case .tapStopped: "tap.stopped"
    case .hotkeyEffect: "hotkey.effect"
    case .switchEnd: "switch.end"
    case .focus: "focus"
    case .focusObserved: "focus.observed"
    case .focusTargetGone: "focus.target.gone"
    case .unminimizeWait: "focus.unminimize"
    case .permissionChanged: "permission.changed"
    case .settingsOpenFailed: "settings.open.failed"
    case .loginItemFailed: "login.item.failed"
    case .updateDisabled: "update.disabled"
    case .updateCheck: "update.check"
    case .updateFound: "update.found"
    case .updateNone: "update.none"
    case .updateFailed: "update.failed"
    case .statusIconFallback: "status.icon.fallback"
    }
  }

  var category: String { TelemetryRecord.category(ofName: name) }

  var level: TelemetryLevel {
    switch self {
    case .cacheGap: .debug
    case .cacheChange, .focusObserved, .axNotified, .unminimizeWait: .debug
    case .tapFailed, .tapDisabled, .settingsOpenFailed, .loginItemFailed, .statusIconFallback,
      .updateFailed:
      .error
    default: .notice
    }
  }

  var fields: [(key: String, value: String)] {
    switch self {
    case .appStarted(let version, let build, let macos):
      [("version", version.token), ("build", build.token), ("macos", macos.token)]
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
    case .axRead(let pid, let app, let windows, let duration):
      [
        ("pid", "\(pid.value)"), ("app", app.token), ("windows", "\(windows.value)"),
        ("ms", "\(duration.value)"),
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
    case .axAttributeReadFailed(let pid, let app, let window, let attribute, let code, let count):
      [
        ("pid", "\(pid.value)"), ("app", app.token), ("window", "\(window.value)"),
        ("attr", attribute.rawValue), ("code", "\(code.value)"), ("count", "\(count.value)"),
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
    case .axNotified(let pid, let notification):
      [("pid", "\(pid.value)"), ("notification", notification.rawValue)]
    case .panelShown(let raw, let listed, let step, let visible):
      [
        ("raw", "\(raw.value)"), ("listed", "\(listed.value)"), ("step", "\(step)"),
        ("visible", "\(visible.value)"),
      ]
    case .cacheChange(let total):
      [("total", "\(total.value)")]
    case .cacheSeeded(let onScreen, let numbers):
      [("on_screen", "\(onScreen.value)"), ("numbers", numbers.rawValue)]
    case .spaceChanged(let apps):
      [("apps", "\(apps.value)")]
    case .hiddenScan(let pids, let windows, let duration):
      [("pids", "\(pids.value)"), ("windows", "\(windows.value)"), ("ms", "\(duration.value)")]
    case .hiddenFocus(let pid, let outcome, let attempt):
      [("pid", "\(pid.value)"), ("outcome", outcome.rawValue), ("attempt", "\(attempt.value)")]
    case .tapCreated, .tapFailed, .tapStopped, .settingsOpenFailed, .statusIconFallback,
      .updateCheck, .updateNone:
      []
    case .tapDisabled(let reason):
      [("reason", reason.rawValue)]
    case .hotkeyEffect(let effect):
      switch effect {
      case .show(let step): [("kind", "show"), ("step", "\(step)")]
      case .select(let step): [("kind", "select"), ("step", "\(step)")]
      case .commit(let step): [("kind", "commit"), ("step", "\(step)")]
      case .hide: [("kind", "hide")]
      }
    case .switchEnd(let outcome, let duration):
      [("outcome", outcome.rawValue), ("ms", "\(duration.value)")]
    case .focus(let pid, let steps):
      [("pid", "\(pid.value)"), ("steps", "\(steps.value)")]
    case .focusObserved(let pid), .focusTargetGone(let pid):
      [("pid", "\(pid.value)")]
    case .unminimizeWait(let pid, let subscribed, let outcome, let duration):
      [
        ("pid", "\(pid.value)"), ("subscribed", subscribed ? "true" : "false"),
        ("outcome", outcome.rawValue), ("ms", "\(duration.value)"),
      ]
    case .permissionChanged(let allowed):
      [("allowed", allowed ? "true" : "false")]
    case .loginItemFailed(let code):
      [("code", code.token)]
    case .updateDisabled(let reason):
      [("reason", reason.rawValue)]
    case .updateFound(let version):
      [("version", version.token)]
    case .updateFailed(let code):
      [("code", code.token)]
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
