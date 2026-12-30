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
