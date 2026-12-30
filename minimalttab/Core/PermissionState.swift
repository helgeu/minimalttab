enum PermissionState: Equatable, Sendable {
  case allowed
  case notAllowed

  init(isTrusted: Bool) {
    self = isTrusted ? .allowed : .notAllowed
  }
}

struct MacOSVersion: Equatable, Sendable {
  let major: Int
  let minor: Int
}

// The privacy pane that holds the Accessibility API permission. The API
// (`AXIsProcessTrusted*`) is the same on every version; only the pane differs.
// Sources: https://developer.apple.com/news/?id=oqng0zjk and https://support.apple.com/149699
enum PermissionPane: Equatable, Sendable {
  case accessibility
  case deviceControlAndDataAccess
  case systemAndAppProtectionOverride

  init(version: MacOSVersion) {
    switch (version.major, version.minor) {
    case (...26, _): self = .accessibility
    case (27, 0...2): self = .deviceControlAndDataAccess
    default: self = .systemAndAppProtectionOverride
    }
  }

  var name: String {
    switch self {
    case .accessibility: "Accessibility"
    case .deviceControlAndDataAccess: "Device Control and Data Access"
    case .systemAndAppProtectionOverride: "System & App Protection Override"
    }
  }

  // The 27.3 pane has no way to open its list directly. The user adds the app by hand.
  var needsManualSteps: Bool { self == .systemAndAppProtectionOverride }
}

enum Permission {
  static func statusTitle(for state: PermissionState, pane: PermissionPane) -> String {
    switch state {
    case .allowed: "\(pane.name): Allowed"
    case .notAllowed: "\(pane.name): Not allowed"
    }
  }

  static func openSettingsTitle(pane: PermissionPane) -> String {
    "Open \(pane.name) Settings…"
  }

  static func showsOpenSettings(for state: PermissionState) -> Bool {
    state == .notAllowed
  }

  /// Polling never stops. A revoke while the app runs shows up at the next poll.
  static func shouldPoll(for state: PermissionState) -> Bool {
    true
  }

  /// Seconds between checks. Fast while waiting for a grant; slow once allowed.
  static func pollInterval(for state: PermissionState) -> Double {
    state == .notAllowed ? 2 : 5
  }

  /// What must run in each state. Hotkey and window cache run only when allowed.
  static func runsServices(for state: PermissionState) -> Bool {
    state == .allowed
  }

  static func noPermissionMessage(pane: PermissionPane) -> String {
    "dump failed: no \(pane.name) permission for this process\n"
  }

  // Shown on macOS 27.3 and later, where Privacy & Security opens but the list does not.
  static func manualStepsTitle(pane: PermissionPane) -> String {
    "Allow MinimAltTab in \(pane.name)"
  }

  static func manualStepsText(pane: PermissionPane) -> String {
    """
    System Settings opens at Privacy & Security.
    1. Click \(pane.name).
    2. Click the + button and choose MinimAltTab.
    3. Click Override System Protections. MinimAltTab must see the windows of every app and raise the one you pick. Choose Apps limits it to a few apps, so the switcher would miss windows.
    4. Click OK next to each warning, click Allow System & App Protection Override, then enter your password.
    Do not use the Accessibility list. It is only for apps that Apple lists as assistive tools.
    """
  }
}

/// Remembers the last state. Reports a state only when it changes.
struct PermissionTracker: Equatable, Sendable {
  private(set) var state: PermissionState

  init(initial: PermissionState) {
    state = initial
  }

  /// Returns the new state when it differs from the last one; nil otherwise.
  mutating func observe(isTrusted: Bool) -> PermissionState? {
    let new = PermissionState(isTrusted: isTrusted)
    guard new != state else { return nil }
    state = new
    return new
  }
}
