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
  private static let maxRetries = 5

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
  private var retained: Unmanaged<AppWorker>?

  private var known: [(element: AXUIElement, id: UInt64)] = []
  private var counter: UInt64 = 0
  private var refreshPending = false
  private var retries = 0
  private var stopped = false

  init(pid: Int32, deliver: @escaping @Sendable (Int32, [WindowInfo]) -> Void) {
    self.pid = pid
    self.deliver = deliver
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

  private func refresh() {
    guard !stopped else { return }
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    guard result == .success, let elements = value as? [AXUIElement] else {
      retryLater(result)
      return
    }
    retries = 0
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

  private func retryLater(_ result: AXError) {
    guard retries < Self.maxRetries, !stopped else {
      Self.log.debug("pid \(self.pid): AX read failed, code \(result.rawValue)")
      return
    }
    retries += 1
    queue.asyncAfter(deadline: .now() + .milliseconds(500 * retries)) { [self] in refresh() }
  }

  private func subscribe(to element: AXUIElement, _ names: [String]) {
    guard let observer else { return }
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    for name in names {
      _ = AXObserverAddNotification(observer, element, name as CFString, refcon)
    }
  }

  private func info(for element: AXUIElement, id: UInt64) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "",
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
  Unmanaged<AppWorker>.fromOpaque(refcon).takeUnretainedValue().requestRefresh()
}
