import ApplicationServices
import Foundation

/// What an `AppWorker` tells its observer. The port carries plain values, so
/// the worker never sees the telemetry sink.
enum AppWorkerSignal: Equatable, Sendable {
  case readBegan
  case readSucceeded(windows: Int)
  case readFailed(code: Int32, attempt: Int)
  case roleReadFailed(window: UInt64, code: Int32, count: Int)
  case attributeReadFailed(window: UInt64, attribute: WindowAttribute, code: Int32, count: Int)
  case subscribeFailed(notification: String, code: Int32)
  case unresponsive(code: Int32)
  case responsive
  case focusTargetGone
  case hiddenFocus(HiddenFocusPlan.Outcome)
  case notified(notification: String)
  case unminimizeWaited(subscribed: Bool, outcome: UnminimizeOutcome, milliseconds: Int)
}

typealias AppWorkerReport = @Sendable (AppWorkerSignal) -> Void

extension AXNotificationName {
  init(axName: String) {
    switch axName {
    case kAXWindowCreatedNotification: self = .windowCreated
    case kAXApplicationHiddenNotification: self = .applicationHidden
    case kAXApplicationShownNotification: self = .applicationShown
    case kAXFocusedWindowChangedNotification: self = .focusedWindowChanged
    case kAXUIElementDestroyedNotification: self = .elementDestroyed
    case kAXTitleChangedNotification: self = .titleChanged
    case kAXWindowMiniaturizedNotification: self = .windowMiniaturized
    case kAXWindowDeminiaturizedNotification: self = .windowDeminiaturized
    default: self = .other
    }
  }
}

/// Decorator for the `AppWorker` report port. It records AX telemetry. The window
/// results do not pass through it.
enum AppWorkerObserver {
  static func observed(
    by sink: TelemetrySink, app: RunningAppRecord, clock: @escaping @Sendable () -> Date = Date.init
  ) -> AppWorkerReport {
    let state = ReadState()
    let name = AppName(app)
    let pid = Pid(app.pid)
    return { signal in
      switch signal {
      case .readBegan:
        state.begin(sink.interval(.axRead), at: clock())
      case .readSucceeded(let windows):
        let elapsed = state.finish(at: clock())
        sink.event(
          .axRead(pid: pid, app: name, windows: Count(windows), duration: Milliseconds(elapsed)))
      case .readFailed(let code, let attempt):
        _ = state.finish(at: clock())
        sink.event(
          .axReadFailed(pid: pid, app: name, code: AXCode(code), attempt: Attempt(attempt)))
      case .roleReadFailed(let window, let code, let count):
        sink.event(
          .axRoleReadFailed(
            pid: pid, app: name, window: WindowRef(window), code: AXCode(code),
            count: Count(count)))
      case .attributeReadFailed(let window, let attribute, let code, let count):
        sink.event(
          .axAttributeReadFailed(
            pid: pid, app: name, window: WindowRef(window), attribute: attribute,
            code: AXCode(code), count: Count(count)))
      case .subscribeFailed(let notification, let code):
        sink.event(
          .axSubscribeFailed(
            pid: pid, notification: AXNotificationName(axName: notification), code: AXCode(code)))
      case .unresponsive(let code):
        sink.event(.axUnresponsive(pid: pid, code: AXCode(code)))
      case .responsive:
        sink.event(.axResponsive(pid: pid))
      case .focusTargetGone:
        sink.event(.focusTargetGone(pid: pid))
      case .hiddenFocus(.focused(let attempts)):
        sink.event(.hiddenFocus(pid: pid, outcome: .focused, attempt: Count(attempts)))
      case .hiddenFocus(.gaveUp(let attempts)):
        sink.event(.hiddenFocus(pid: pid, outcome: .gaveUp, attempt: Count(attempts)))
      case .notified(let notification):
        sink.event(.axNotified(pid: pid, notification: AXNotificationName(axName: notification)))
      case .unminimizeWaited(let subscribed, let outcome, let milliseconds):
        sink.event(
          .unminimizeWait(
            pid: pid, subscribed: subscribed, outcome: outcome, duration: Milliseconds(milliseconds)
          ))
      }
    }
  }
}

private final class ReadState: @unchecked Sendable {
  private let lock = NSLock()
  private var handle: IntervalHandle?
  private var start = Date.distantPast

  func begin(_ handle: IntervalHandle, at date: Date) {
    lock.lock()
    defer { lock.unlock() }
    self.handle?.end()
    self.handle = handle
    start = date
  }

  /// Ends the open interval. Returns the elapsed milliseconds.
  func finish(at date: Date) -> Int {
    lock.lock()
    defer { lock.unlock() }
    handle?.end()
    handle = nil
    return max(0, Int((date.timeIntervalSince(start) * 1000).rounded()))
  }
}
