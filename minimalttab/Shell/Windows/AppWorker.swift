import AppKit
import ApplicationServices
import Foundation

/// Reads the windows of one app. All AX calls run on this worker's own serial
/// queue, so a hung app blocks only its own queue. The main thread never calls AX.
/// The mutable state is used only on `queue`, except `retained` (main thread only).
final class AppWorker: @unchecked Sendable {
  static let timeout: Float = 0.25
  static let debounce: DispatchTimeInterval = .milliseconds(100)
  /// A hidden-window scan reads this many ids, then lets other work on the queue run.
  static let scanChunk = 128

  static let appNotifications = [
    kAXWindowCreatedNotification, kAXApplicationHiddenNotification,
    kAXApplicationShownNotification, kAXFocusedWindowChangedNotification,
  ]
  static let windowNotifications = [
    kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
    kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
  ]

  let pid: Int32
  let app: AXUIElement
  let queue: DispatchQueue
  let observer: AXObserver?
  let deliver: @Sendable (Int32, [WindowInfo]) -> Void
  let deliverFocus: @Sendable (Int32, UInt64?, CGPoint?) -> Void
  let report: AppWorkerReport
  let privateAX: PrivateAX
  var retained: Unmanaged<AppWorker>?
  let deminiaturized = DispatchSemaphore(value: 0)

  var known: [(element: AXUIElement, id: UInt64)] = []
  var destroyed: [AXUIElement] = []
  var created: [AXUIElement] = []
  var failingSince: [UInt64: Int] = [:]
  var counter: UInt64 = 0
  var refreshPending = false
  var failures = 0
  var appSubscriptions = SubscriptionRetry(pending: AppWorker.appNotifications)
  var windowSubscriptions: [UInt64: SubscriptionRetry] = [:]
  var subscriptionRounds = RetryRounds(limit: SubscriptionRetry.maxRounds)
  var retryBudget = ReadRetryBudget()
  var deminiaturizeSubscribed: Set<UInt64> = []
  var lastRoles: [UInt64: String] = [:]
  var lastAttributes: [UInt64: KeptAttributes] = [:]
  var refreshSlot = RefreshSlot()
  var roleLog = RoleLogLimiter()
  var attributeLog = AttributeLogLimiter()
  var stopped = false
  var hiddenState = HiddenPidState()
  var hiddenElements: [(number: UInt32, element: AXUIElement)] = []
  var hiddenScan: (cursor: HiddenScanCursor<AXUIElement>, wanted: Set<UInt32>)?
  var hiddenBusyRounds = RetryRounds(limit: 3)
  var focusGeneration = 0
  var hiddenFocusPlan = HiddenFocusPlan()
  var hiddenFocusTarget: (element: AXUIElement, number: UInt32)?

  init(
    pid: Int32, deliver: @escaping @Sendable (Int32, [WindowInfo]) -> Void,
    deliverFocus: @escaping @Sendable (Int32, UInt64?, CGPoint?) -> Void,
    report: @escaping AppWorkerReport = { _ in }, privateAX: PrivateAX = .live
  ) {
    self.pid = pid
    self.deliver = deliver
    self.deliverFocus = deliverFocus
    self.report = report
    self.privateAX = privateAX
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
      subscribe(to: app, &appSubscriptions)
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

  /// Safe from any thread. Records a window that the app reports as destroyed, then refreshes.
  func noteDestroyed(_ element: AXUIElement) {
    nonisolated(unsafe) let gone = element
    queue.async { [self] in
      guard !stopped else { return }
      destroyed.append(gone)
    }
    requestRefresh()
  }

  /// Safe from any thread. Records the window of a created notification, then refreshes.
  /// The window list may omit the new window, for example on another Space.
  func noteCreated(_ element: AXUIElement) {
    nonisolated(unsafe) let new = element
    queue.async { [self] in
      guard !stopped else { return }
      created = SpaceRefresh.appendingDistinct(new, to: created) { CFEqual($0, $1) }
    }
    requestRefresh()
  }

  func refresh() {
    guard !stopped else { return }
    report(.readBegan)
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    guard result == .success, let elements = value as? [AXUIElement] else {
      retryLater(result)
      return
    }
    var entries = elements.map { entry(for: $0) }
    entries += offSpaceEntries(listed: entries)
    known = entries
    created = []
    forgetDroppedHiddenWindows(entries)
    destroyed = destroyed.filter { gone in entries.contains { CFEqual($0.element, gone) } }
    windowSubscriptions = windowSubscriptions.filter { id, _ in entries.contains { $0.id == id } }
    deminiaturizeSubscribed = deminiaturizeSubscribed.filter { id in
      entries.contains { $0.id == id }
    }
    resubscribe()
    let resolution = WindowReadRetry.resolve(
      reads: entries.map { readWindow($0.element, id: $0.id) }, lastKnown: lastRoles,
      lastAttributes: lastAttributes)
    lastRoles = resolution.roles
    lastAttributes = resolution.attributes
    let seconds = Self.nowMilliseconds() / 1000
    for line in roleLog.lines(for: resolution.failures, nowSeconds: seconds) {
      report(
        .roleReadFailed(
          window: line.failure.windowID, code: line.failure.code, count: line.count))
    }
    for line in attributeLog.lines(for: resolution.attributeFailures, nowSeconds: seconds) {
      report(
        .attributeReadFailed(
          window: line.failure.windowID, attribute: line.failure.attribute,
          code: line.failure.code, count: line.count))
    }
    if failures > 0 { report(.responsive) }
    failures = 0
    retryBudget.observe(resolution)
    if let round = retryBudget.upcoming(for: resolution),
      scheduleRefresh(afterMilliseconds: RefreshBackoff.delayMilliseconds(afterFailures: round))
    {
      retryBudget.consume(for: resolution)
    }
    report(.readSucceeded(windows: resolution.windows.count))
    deliver(pid, resolution.windows)
  }

  /// The known entry of a window, or a new entry with the next id.
  func entry(for element: AXUIElement) -> (element: AXUIElement, id: UInt64) {
    if let match = known.first(where: { CFEqual($0.element, element) }) { return match }
    counter += 1
    AXUIElementSetMessagingTimeout(element, Self.timeout)
    let id = UInt64(pid) << 32 | counter
    windowSubscriptions[id] = SubscriptionRetry(pending: Self.windowNotifications)
    subscriptionRounds.reset()
    return (element, id)
  }

  /// Windows that the new list omits: known ones and ones from created notifications.
  /// The app may omit a window on another Space. Keep one while its element answers a role
  /// read and the app has not destroyed it.
  func offSpaceEntries(
    listed: [(element: AXUIElement, id: UInt64)]
  ) -> [(element: AXUIElement, id: UInt64)] {
    var createdEntries: [(element: AXUIElement, id: UInt64)] = []
    for element in created {
      let seen = listed + createdEntries
      createdEntries.append(seen.first { CFEqual($0.element, element) } ?? entry(for: element))
    }
    let pool = known + createdEntries.filter { new in !known.contains { $0.id == new.id } }
    let omitted = SpaceRefresh.omitted(
      listed: listed.map(\.id), known: known.map(\.id), created: createdEntries.map(\.id))
    let missing = omitted.compactMap { id in pool.first { $0.id == id } }
    let now = Self.nowMilliseconds()
    let probes = missing.map { entry -> KnownWindowProbe in
      var role: CFTypeRef?
      let code = AXUIElementCopyAttributeValue(entry.element, kAXRoleAttribute as CFString, &role)
      return KnownWindowProbe(
        id: entry.id, destroyed: destroyed.contains { CFEqual($0, entry.element) },
        readCode: code.rawValue, failingSinceMilliseconds: failingSince[entry.id])
    }
    let decisions = OffSpaceKeep.decide(probes, nowMilliseconds: now)
    failingSince = decisions.reduce(into: [:]) { result, decision in
      if decision.keep, let since = decision.failingSinceMilliseconds {
        result[decision.id] = since
      }
    }
    let keep = Set(decisions.filter(\.keep).map(\.id))
    return missing.filter { keep.contains($0.id) }
  }

  static func nowMilliseconds() -> Int {
    Int(DispatchTime.now().uptimeNanoseconds / 1_000_000)
  }

  /// At most one delayed refresh is pending. A new request replaces it only when it is
  /// due earlier. Returns true when a timer was started for this request.
  @discardableResult
  func scheduleRefresh(afterMilliseconds delay: Int) -> Bool {
    guard !stopped,
      let generation = refreshSlot.request(
        nowMilliseconds: Self.nowMilliseconds(), delayMilliseconds: delay)
    else { return false }
    queue.asyncAfter(deadline: .now() + .milliseconds(delay)) { [self] in
      guard refreshSlot.fire(generation: generation) else { return }
      refresh()
    }
    return true
  }

  // The old windows stay while the app fails. The app may only be slow.
  func retryLater(_ result: AXError) {
    guard !stopped else { return }
    failures += 1
    report(.readFailed(code: result.rawValue, attempt: failures))
    let delay = RefreshBackoff.delayMilliseconds(afterFailures: failures)
    if failures == RefreshBackoff.unresponsiveThreshold {
      report(.unresponsive(code: result.rawValue))
    }
    scheduleRefresh(afterMilliseconds: delay)
  }

  /// Reads the role, title, minimized flag, subrole and window number of one window.
  func readWindow(_ element: AXUIElement, id: UInt64) -> WindowRoleRead {
    var role: CFTypeRef?
    let roleCode = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
    let title = string(element, kAXTitleAttribute)
    let minimized = bool(element, kAXMinimizedAttribute)
    let subrole = string(element, kAXSubroleAttribute)
    return WindowRoleRead(
      info: WindowInfo(
        id: id, windowID: privateAX.windowNumber(of: element), pid: pid, bundleID: nil, appName: "",
        title: title.value ?? "", isMinimized: minimized.value ?? false,
        isAppHidden: false,
        role: role as? String, subrole: subrole.value),
      roleCode: roleCode.rawValue, titleCode: title.code, minimizedCode: minimized.code,
      subroleCode: subrole.code
    )
  }

  func string(_ element: AXUIElement, _ attribute: String) -> (
    value: String?, code: Int32
  ) {
    var value: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (code == .success ? value as? String : nil, code.rawValue)
  }

  func bool(_ element: AXUIElement, _ attribute: String) -> (value: Bool?, code: Int32) {
    var value: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (code == .success ? value as? Bool : nil, code.rawValue)
  }
}

private func appObserverCallback(
  _ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
  _ refcon: UnsafeMutableRawPointer?
) {
  guard let refcon else { return }
  let worker = Unmanaged<AppWorker>.fromOpaque(refcon).takeUnretainedValue()
  worker.noteNotification(notification as String)
  if notification as String == kAXFocusedWindowChangedNotification {
    worker.requestFocusRead()
  } else if notification as String == kAXUIElementDestroyedNotification {
    worker.noteDestroyed(element)
  } else if notification as String == kAXWindowDeminiaturizedNotification {
    worker.noteDeminiaturized()
    worker.requestRefresh()
  } else if notification as String == kAXWindowCreatedNotification {
    worker.noteCreated(element)
  } else {
    worker.requestRefresh()
  }
}
