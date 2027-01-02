import AppKit
import ApplicationServices
import Foundation

/// The focus read and the focus steps of `AppWorker`. Everything here runs on `queue`.
extension AppWorker {
  /// Safe from any thread. Reads the focused window of the app and delivers its
  /// id and the center of its frame (global display coordinates, top-left origin).
  /// It reads a few attributes. It does not read the whole window list, unless
  /// the focused window is new. Any failed read (no focused
  /// window or an AX error) delivers nil, so the stored focus centre never goes stale.
  func requestFocusRead() {
    queue.async { [self] in
      guard !stopped else { return }
      var value: CFTypeRef?
      let result = AXUIElementCopyAttributeValue(
        app, kAXFocusedWindowAttribute as CFString, &value)
      guard
        result == .success,
        let focused = value, CFGetTypeID(focused) == AXUIElementGetTypeID()
      else {
        deliverFocus(pid, nil, nil)
        return
      }
      let element = unsafeDowncast(focused, to: AXUIElement.self)
      if known.first(where: { CFEqual($0.element, element) }) == nil { refresh() }
      if let match = known.first(where: { CFEqual($0.element, element) }) {
        deliverFocus(pid, match.id, center(of: element))
      } else {
        deliverFocus(pid, nil, nil)
      }
    }
  }

  func center(of element: AXUIElement) -> CGPoint? {
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard let position = axValue(element, kAXPositionAttribute),
      let extent = axValue(element, kAXSizeAttribute),
      AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(extent, .cgSize, &size)
    else { return nil }
    return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
  }

  func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
      let raw = value, CFGetTypeID(raw) == AXValueGetTypeID()
    else { return nil }
    return unsafeDowncast(raw, to: AXValue.self)
  }

  /// Runs the AX steps of a focus plan on this worker's queue. `done` runs on that queue.
  func perform(
    _ steps: [FocusStep], onWindow id: UInt64, done: @escaping @Sendable () -> Void
  ) {
    queue.async { [self] in
      defer { done() }
      focusGeneration += 1
      hiddenFocusTarget = nil
      guard let window = known.first(where: { $0.id == id })?.element else {
        report(.focusTargetGone)
        return
      }
      for step in steps { run(step, on: window, id: id) }
      if let number = hiddenElements.first(where: { CFEqual($0.element, window) })?.number {
        beginHiddenFocus(window, number: number)
      }
    }
  }

  func run(_ step: FocusStep, on window: AXUIElement, id: UInt64) {
    switch step {
    case .unhideApp, .reopenApp:
      // The main thread runs these. `WindowFocuser` sends only steps with `usesAccessibility`.
      return
    case .unminimize:
      let subscribed = deminiaturizeSubscribed.contains(id)
      let result = UnminimizeStep.run(unminimizePorts(for: window), subscribed: subscribed)
      report(
        .unminimizeWaited(
          subscribed: subscribed, outcome: result.outcome, milliseconds: result.milliseconds))
    case .raise:
      AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    case .makeMain:
      AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    case .activateApp:
      AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
  }

  func unminimizePorts(for window: AXUIElement) -> UnminimizePorts {
    UnminimizePorts(
      takeSignal: { [self] in deminiaturized.wait(timeout: .now()) == .success },
      unminimize: {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
      },
      readMinimized: { [self] in bool(window, kAXMinimizedAttribute).value },
      waitForSignal: { [self] milliseconds in
        _ = deminiaturized.wait(timeout: .now() + .milliseconds(milliseconds))
      },
      nowMilliseconds: Self.nowMilliseconds)
  }

  /// Safe from any thread. Reports the AX notification that the app sent.
  func noteNotification(_ name: String) {
    report(.notified(notification: name))
  }

  /// Safe from any thread. Wakes the wait of `UnminimizeStep`.
  func noteDeminiaturized() {
    deminiaturized.signal()
  }
}
