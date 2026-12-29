enum LoginItemStatus: Equatable, Sendable {
  case notRegistered
  case enabled
  case requiresApproval
  case notFound
}

enum LoginItemAction: Equatable, Sendable {
  case register
  case unregister
  case openSettings
}

enum LaunchAtLogin {
  static let title = "Launch at login"
  static let settingsPane = "Login Items & Extensions"
  static let approvalMessage =
    "Allow MinimAltTab in System Settings → General → \(settingsPane)."

  static func errorMessage(for action: LoginItemAction, detail: String) -> String {
    let what = action == .register ? "turn on" : "turn off"
    return "MinimAltTab could not \(what) Launch at login. \(detail)"
  }

  static func isChecked(for status: LoginItemStatus) -> Bool {
    status == .enabled
  }

  static func message(for status: LoginItemStatus) -> String? {
    status == .requiresApproval ? approvalMessage : nil
  }

  static func action(for status: LoginItemStatus) -> LoginItemAction {
    switch status {
    case .enabled: .unregister
    case .requiresApproval: .openSettings
    case .notRegistered, .notFound: .register
    }
  }
}
