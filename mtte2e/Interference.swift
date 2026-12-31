import Foundation

/// System-wide input event counts (`CGEventSource.counterForEventType`, no Input Monitoring needed).
/// Mouse moves are not counted: a still mouse is not proven to give zero moves.
struct InputCounts: Equatable {
  var keyDowns = 0
  var mouseDowns = 0
  var scrolls = 0

  var total: Int { keyDowns + mouseDowns + scrolls }

  /// Input that came from outside the harness: `now - baseline - posted`, never below zero per kind.
  static func foreign(baseline: InputCounts, now: InputCounts, posted: InputCounts) -> InputCounts {
    InputCounts(
      keyDowns: max(0, now.keyDowns - baseline.keyDowns - posted.keyDowns),
      mouseDowns: max(0, now.mouseDowns - baseline.mouseDowns - posted.mouseDowns),
      scrolls: max(0, now.scrolls - baseline.scrolls - posted.scrolls))
  }

  var summary: String {
    "\(keyDowns) key press(es), \(mouseDowns) mouse click(s), \(scrolls) scroll event(s)"
  }
}

enum FailureVerdict: Equatable {
  /// A product failure. `hint` names a foreign front app, which is no proof of user input.
  case product(hint: String?)
  /// The environment spoiled the run: input that the harness did not post.
  case inconclusive(reason: String)
}

/// Pure decision for a failed check. INCONCLUSIVE needs proof of foreign input. A foreign
/// front app alone stays a product failure: a switcher bug can bring the terminal to the front.
func judgeFailure(
  frontPid: Int32?, allowedPids: Set<Int32>, foreign: InputCounts
) -> FailureVerdict {
  let frontText = frontPid.map(String.init) ?? "none"
  let foreignFront = frontPid.map { !allowedPids.contains($0) } ?? true
  if foreign.total > 0 {
    let focus = foreignFront ? "; another app is in front (pid \(frontText))" : ""
    return .inconclusive(reason: "input that the test did not post: \(foreign.summary)\(focus)")
  }
  return .product(hint: foreignFront ? "another app is in front (pid \(frontText))" : nil)
}
