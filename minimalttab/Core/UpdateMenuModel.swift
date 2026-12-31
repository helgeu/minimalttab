import Foundation

enum UpdateMenuAction: Equatable, Sendable {
  case checkForUpdates
  case toggleAutomaticChecks
  case none
}

struct UpdateMenuItem: Equatable, Sendable {
  let action: UpdateMenuAction
  let title: String
  let isEnabled: Bool
  let isChecked: Bool
}

struct UpdateMenuInput: Equatable, Sendable {
  var policy: UpdatePolicy
  var canCheck: Bool
  var automaticChecks: Bool
  var availableVersion: String?
}

struct UpdateMenuState: Equatable, Sendable {
  let items: [UpdateMenuItem]
  let showDot: Bool

  static let checkTitle = "Check for Updates…"
  static let automaticTitle = "Check automatically"

  static func title(forAvailable version: String) -> String { "Update to \(version)…" }

  static func offTitle(for reason: UpdateDisabledReason) -> String {
    switch reason {
    case .debugBuild: "Updates are off in MinimAltTab Dev"
    case .noFeed, .noKey: "Updates are not set up in this build"
    }
  }

  static func make(_ input: UpdateMenuInput) -> UpdateMenuState {
    switch input.policy {
    case .disabled(let reason):
      return UpdateMenuState(
        items: [
          UpdateMenuItem(
            action: .none, title: offTitle(for: reason), isEnabled: false, isChecked: false),
          UpdateMenuItem(
            action: .checkForUpdates, title: checkTitle, isEnabled: false, isChecked: false),
          UpdateMenuItem(
            action: .toggleAutomaticChecks, title: automaticTitle, isEnabled: false,
            isChecked: false),
        ], showDot: false)
    case .enabled:
      let version = input.availableVersion
      return UpdateMenuState(
        items: [
          UpdateMenuItem(
            action: .checkForUpdates,
            title: version.map(title(forAvailable:)) ?? checkTitle,
            isEnabled: version != nil || input.canCheck, isChecked: false),
          UpdateMenuItem(
            action: .toggleAutomaticChecks, title: automaticTitle, isEnabled: true,
            isChecked: input.automaticChecks),
        ], showDot: version != nil)
    }
  }
}

/// Tracks an update that Sparkle found while MinimAltTab shows no alert itself.
struct UpdateReminder: Equatable, Sendable {
  private(set) var version: String?

  /// Sparkle reports an update. A reminder starts only for a scheduled check
  /// that the standard user driver does not show by itself.
  mutating func updateFound(version: String, userInitiated: Bool, driverShowsIt: Bool) {
    if !userInitiated && !driverShowsIt { self.version = version }
  }

  mutating func sessionFinished() { version = nil }
}
