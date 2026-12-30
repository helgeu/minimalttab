import Foundation

enum AboutStep: Equatable {
  case requestActivation
  case orderFrontPanel
  case liftAboveOtherApps
  case makeKey
  case orderFrontRegardless
  case restoreLevel
}

struct AboutWindowCandidate: Equatable {
  let className: String
  let isVisible: Bool
  let isTitled: Bool
}

enum AboutPresentation {
  static let steps: [AboutStep] = [
    .requestActivation, .orderFrontPanel, .liftAboveOtherApps, .makeKey,
    .orderFrontRegardless, .restoreLevel,
  ]

  static let restoreDelay: TimeInterval = 0.5

  static func pickPanel(from candidates: [AboutWindowCandidate]) -> Int? {
    let shown = candidates.indices.filter { candidates[$0].isVisible && candidates[$0].isTitled }
    return shown.first { candidates[$0].className.contains("About") } ?? shown.last
  }
}

/// The level of the About panel. A restore always gives `.normal`. It never returns a saved
/// level, so two opens within the restore delay cannot leave the panel floating.
struct AboutPanelLevel: Equatable {
  enum Level: Equatable {
    case normal
    case floating
  }

  private(set) var current = Level.normal

  mutating func lift() {
    current = .floating
  }

  mutating func restore() {
    current = .normal
  }
}
