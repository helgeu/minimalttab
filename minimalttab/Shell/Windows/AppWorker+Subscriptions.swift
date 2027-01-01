import AppKit
import ApplicationServices
import Foundation

/// The AX notification subscriptions of `AppWorker`.
extension AppWorker {
  /// Subscribes to the names that are still pending. Failures that can heal stay pending.
  func subscribe(
    to element: AXUIElement, _ tracker: inout SubscriptionRetry, windowID: UInt64? = nil
  ) {
    guard let observer else { return }
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    for name in tracker.pending {
      let code = AXObserverAddNotification(observer, element, name as CFString, refcon).rawValue
      tracker.record(name, code: code)
      if let windowID, name == kAXWindowDeminiaturizedNotification,
        SubscriptionRetry.succeeded.contains(code)
      {
        deminiaturizeSubscribed.insert(windowID)
      }
      if !SubscriptionRetry.succeeded.contains(code) {
        report(.subscribeFailed(notification: name, code: code))
      }
    }
  }

  func resubscribe() {
    subscribe(to: app, &appSubscriptions)
    for entry in known {
      guard var tracker = windowSubscriptions[entry.id], !tracker.isComplete else { continue }
      subscribe(to: entry.element, &tracker, windowID: entry.id)
      windowSubscriptions[entry.id] = tracker
    }
    let incomplete =
      !appSubscriptions.isComplete || windowSubscriptions.values.contains { !$0.isComplete }
    guard incomplete else {
      subscriptionRounds.reset()
      return
    }
    guard let round = subscriptionRounds.upcoming else { return }
    if scheduleRefresh(afterMilliseconds: RefreshBackoff.delayMilliseconds(afterFailures: round)) {
      subscriptionRounds.consume()
    }
  }
}
