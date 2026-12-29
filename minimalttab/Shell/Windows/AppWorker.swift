import ApplicationServices
import Foundation
import os

/// Reads the windows of one app. All AX calls run on this worker's own serial
/// queue, so a hung app blocks only its own queue. The main thread never calls AX.
/// The mutable state is used only on `queue`, except `retained` (main thread only).
final class AppWorker: @unchecked Sendable {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "windows")
  private static let timeout: Float = 0.25
  private static let debounce: DispatchTimeInterval = .milliseconds(100)

  private static let appNotifications = [
    kAXWindowCreatedNotification, kAXApplicationHiddenNotification,
    kAXApplicationShownNotification, kAXFocusedWindowChangedNotification,
  ]
  private static let windowNotifications = [
    kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
    kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
  ]

  private let pid: Int32
  private let app: AXUIElement
  private let queue: DispatchQueue
  private let observer: AXObserver?
  private let deliver: @Sendable (Int32, [WindowInfo]) -> Void
  private let deliverFocus: @Sendable (Int32, UInt64?, CGPoint?) -> Void
  private var retained: Unmanaged<AppWorker>?

  private var known: [(element: AXUIElement, id: UInt64)] = []
  private var counter: UInt64 = 0
  private var refreshPending = false
  private var failures = 0
  private var stopped = false

  init(
    pid: Int32, deliver: @escaping @Sendable (Int32, [WindowInfo]) -> Void,
    deliverFocus: @escaping @Sendable (Int32, UInt64?, CGPoint?) -> Void
  ) {
    self.pid = pid
    self.deliver = deliver
    self.deliverFocus = deliverFocus
    app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, Self.timeout)
    queue = DispatchQueue(label: "io.github.helgeu.minimalttab.ax.\(pid)")
    var created: AXObserver?
    observer = AXObserverCreate(pid, appObserverCallback, &created) == .success ? created : nil
  }

  /// Call on the main thread.
  func start() {
    retained = Unmanaged.passRetained(self)
    if let observer {
      CFRunLoopAddSource(
        CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
    queue.async { [self] in
      subscribe(to: app, Self.appNotifications)
      refresh()
    }
  }

  /// Call on the main thread. After this call no callback fires.
  func stop() {
    if let observer {
      CFRunLoopRemoveSource(
        CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
    retained?.release()
    retained = nil
    queue.async { [self] in stopped = true }
  }

  /// Safe from any thread. Many calls in a short time give one refresh.
  func requestRefresh() {
    queue.async { [self] in
      guard !refreshPending, !stopped else { return }
      refreshPending = true
      queue.asyncAfter(deadline: .now() + Self.debounce) { [self] in
        refreshPending = false
        refresh()
      }
    }
  }

  /// Safe from any thread. Reads the focused window of the app and delivers its
  /// id and the center of its frame (global display coordinates, top-left origin).
  /// It reads a few attributes. It does not read the whole window list, unless
  /// the focused window is new. An app with no focused window delivers nil.
  func requestFocusRead() {
    queue.async { [self] in
      guard !stopped else { return }
      var value: CFTypeRef?
      let result = AXUIElementCopyAttributeValue(
        app, kAXFocusedWindowAttribute as CFString, &value)
      if result == .noValue {
        deliverFocus(pid, nil, nil)
        return
      }
      guard
        result == .success,
        let focused = value, CFGetTypeID(focused) == AXUIElementGetTypeID()
      else { return }
      let element = focused as! AXUIElement
      if known.first(where: { CFEqual($0.element, element) }) == nil { refresh() }
      if let match = known.first(where: { CFEqual($0.element, element) }) {
        deliverFocus(pid, match.id, center(of: element))
      }
    }
  }

  private func center(of element: AXUIElement) -> CGPoint? {
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard let position = axValue(element, kAXPositionAttribute),
      let extent = axValue(element, kAXSizeAttribute),
      AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(extent, .cgSize, &size)
    else { return nil }
    return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
  }

  private func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
      let raw = value, CFGetTypeID(raw) == AXValueGetTypeID()
    else { return nil }
    return (raw as! AXValue)
  }

  /// Runs the AX steps of a focus plan on this worker's queue. `done` runs on that queue.
  func perform(
    _ steps: [FocusStep], onWindow id: UInt64, done: @escaping @Sendable () -> Void
  ) {
    queue.async { [self] in
      defer { done() }
      guard let window = known.first(where: { $0.id == id })?.element else {
        Self.log.notice("pid \(self.pid): focus target is gone")
        return
      }
      for step in steps { run(step, on: window) }
    }
  }

  private func run(_ step: FocusStep, on window: AXUIElement) {
    let result: AXError
    switch step {
    case .unhideApp:
      return
    case .unminimize:
      result = AXUIElementSetAttributeValue(
        window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
      waitUntilNotMinimized(window)
    case .raise:
      result = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    case .makeMain:
      result = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    case .activateApp:
      result = AXUIElementSetAttributeValue(
        app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
    if result != .success {
      Self.log.notice(
        "pid \(self.pid): focus step \(String(describing: step)) failed, code \(result.rawValue)")
    }
  }

  private func waitUntilNotMinimized(_ window: AXUIElement) {
    for _ in 0..<25 where bool(window, kAXMinimizedAttribute) ?? false {
      Thread.sleep(forTimeInterval: 0.02)
    }
  }

  private func refresh() {
    guard !stopped else { return }
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    guard result == .success, let elements = value as? [AXUIElement] else {
      retryLater(result)
      return
    }
    if failures > 0 { Self.log.notice("pid \(self.pid): AX responsive again") }
    failures = 0
    let entries = elements.map { element -> (element: AXUIElement, id: UInt64) in
      if let match = known.first(where: { CFEqual($0.element, element) }) { return match }
      counter += 1
      AXUIElementSetMessagingTimeout(element, Self.timeout)
      subscribe(to: element, Self.windowNotifications)
      return (element, UInt64(pid) << 32 | counter)
    }
    known = entries
    deliver(pid, entries.map { info(for: $0.element, id: $0.id) })
  }

  // The old windows stay while the app fails. The app may only be slow.
  private func retryLater(_ result: AXError) {
    guard !stopped else { return }
    failures += 1
    let delay = RefreshBackoff.delayMilliseconds(afterFailures: failures)
    if failures == RefreshBackoff.unresponsiveThreshold {
      Self.log.notice("pid \(self.pid): AX unresponsive, code \(result.rawValue)")
    }
    queue.asyncAfter(deadline: .now() + .milliseconds(delay)) { [self] in refresh() }
  }

  private func subscribe(to element: AXUIElement, _ names: [String]) {
    guard let observer else { return }
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    for name in names {
      let result = AXObserverAddNotification(observer, element, name as CFString, refcon)
      if result != .success, result != .notificationAlreadyRegistered {
        Self.log.debug("pid \(self.pid): subscribe \(name) failed, code \(result.rawValue)")
      }
    }
  }

  private func info(for element: AXUIElement, id: UInt64) -> WindowInfo {
    WindowInfo(
      id: id, windowID: WindowNumber.of(element), pid: pid, bundleID: nil, appName: "",
      title: string(element, kAXTitleAttribute) ?? "",
      isMinimized: bool(element, kAXMinimizedAttribute) ?? false,
      isAppHidden: false,
      role: string(element, kAXRoleAttribute), subrole: string(element, kAXSubroleAttribute))
  }

  private func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
    else { return nil }
    return value as? String
  }

  private func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
    else { return nil }
    return value as? Bool
  }
}

private func appObserverCallback(
  _ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
  _ refcon: UnsafeMutableRawPointer?
) {
  guard let refcon else { return }
  let worker = Unmanaged<AppWorker>.fromOpaque(refcon).takeUnretainedValue()
  if notification as String == kAXFocusedWindowChangedNotification {
    worker.requestFocusRead()
  } else {
    worker.requestRefresh()
  }
}
