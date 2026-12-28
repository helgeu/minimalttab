enum PermissionState: Equatable, Sendable {
  case allowed
  case notAllowed

  init(isTrusted: Bool) {
    self = isTrusted ? .allowed : .notAllowed
  }
}

enum Permission {
  static let name = "Device Control and Data Access"

  static func statusTitle(for state: PermissionState) -> String {
    switch state {
    case .allowed: "\(name): Allowed"
    case .notAllowed: "\(name): Not allowed"
    }
  }

  static let openSettingsTitle = "Open \(name) Settings…"

  static func showsOpenSettings(for state: PermissionState) -> Bool {
    state == .notAllowed
  }

  static func shouldPoll(for state: PermissionState) -> Bool {
    state == .notAllowed
  }
}
