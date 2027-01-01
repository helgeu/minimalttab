/// What the Copy Diagnostics item of the status menu shows. The shell applies it to the
/// existing item, so the menu object stays the same while it is open.
enum CopyDiagnosticsState: Equatable, Sendable {
  case idle
  case copying

  static let idleTitle = "Copy Diagnostics"
  static let copyingTitle = "Copying…"

  var title: String {
    switch self {
    case .idle: Self.idleTitle
    case .copying: Self.copyingTitle
    }
  }

  /// The item is off while a copy runs, so a second click cannot start a second read.
  var isEnabled: Bool { self == .idle }
}
