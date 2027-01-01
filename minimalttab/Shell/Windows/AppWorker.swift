import AppKit
import ApplicationServices
import Foundation

/// Reads the windows of one app. All AX calls run on this worker's own serial
/// queue, so a hung app blocks only its own queue. The main thread never calls AX.
/// The mutable state is used only on `queue`, except `retained` (main thread only).
final class AppWorker: @unchecked Sendable {
  private static let timeout: Float = 0.25
  private static let debounce: DispatchTimeInterval = .milliseconds(100)
  /// A hidden-window scan reads this many ids, then lets other work on the queue run.
  private static let scanChunk = 128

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
  private let report: AppWorkerReport
  private let privateAX: PrivateAX
  private var retained: Unmanaged<AppWorker>?
  private let deminiaturized = DispatchSemaphore(value: 0)

  private var known: [(element: AXUIElement, id: UInt64)] = []
  private var destroyed: [AXUIElement] = []
  private var created: [AXUIElement] = []
  private var failingSince: [UInt64: Int] = [:]
  private var counter: UInt64 = 0
  private var refreshPending = false
  private var failures = 0
  private var appSubscriptions = SubscriptionRetry(pending: AppWorker.appNotifications)
  private var windowSubscriptions: [UInt64: SubscriptionRetry] = [:]
  private var subscriptionRounds = RetryRounds(limit: SubscriptionRetry.maxRounds)
  private var roleRounds = RetryRounds(limit: nil)
  private var deminiaturizeSubscribed: Set<UInt64> = []
  private var lastRoles: [UInt64: String] = [:]
  private var lastAttributes: [UInt64: KeptAttributes] = [:]
  private var refreshSlot = RefreshSlot()
  private var roleLog = RoleLogLimiter()
  private var attributeLog = AttributeLogLimiter()
  private var stopped = false
  private var hiddenState = HiddenPidState()
  private var hiddenElements: [(number: UInt32, element: AXUIElement)] = []
  private var hiddenScan: (cursor: HiddenScanCursor<AXUIElement>, wanted: Set<UInt32>)?
  private var hiddenBusyRounds = RetryRounds(limit: 3)
  private var focusGeneration = 0
  private var hiddenFocusPlan = HiddenFocusPlan()
  private var hiddenFocusTarget: (element: AXUIElement, number: UInt32)?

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
      let element = focused as! AXUIElement
      if known.first(where: { CFEqual($0.element, element) }) == nil { refresh() }
      if let match = known.first(where: { CFEqual($0.element, element) }) {
        deliverFocus(pid, match.id, center(of: element))
      } else {
        deliverFocus(pid, nil, nil)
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

  private func run(_ step: FocusStep, on window: AXUIElement, id: UInt64) {
    switch step {
    case .unhideApp:
      // The main thread unhides. `WindowFocuser` sends only steps with `usesAccessibility`.
      return
    case .unminimize:
      UnminimizeWait.run(
        drain: { UnminimizeWait.drain { deminiaturized.wait(timeout: .now()) == .success } },
        unminimize: {
          AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        },
        wait: {
          waitUntilNotMinimized(window, subscribed: deminiaturizeSubscribed.contains(id))
        })
    case .raise:
      AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    case .makeMain:
      AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    case .activateApp:
      AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
  }

  /// Waits for the deminiaturized notification. Each wake-up reads the state again,
  /// so a notification that came early or for another window does no harm.
  private func waitUntilNotMinimized(_ window: AXUIElement, subscribed: Bool) {
    let start = DispatchTime.now()
    while true {
      let nanos = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
      let elapsed = Int(nanos / 1_000_000)
      switch UnminimizeWait.decide(
        minimized: bool(window, kAXMinimizedAttribute).value, elapsedMilliseconds: elapsed,
        subscribed: subscribed)
      {
      case .done, .timedOut:
        return
      case .wait(let milliseconds):
        _ = deminiaturized.wait(timeout: .now() + .milliseconds(milliseconds))
      }
    }
  }

  /// Safe from any thread. Wakes a wait in `waitUntilNotMinimized`.
  func noteDeminiaturized() {
    deminiaturized.signal()
  }

  // MARK: Windows that the public list omits (`PrivateAX`)

  /// Safe from any thread. Looks for windows of this app that the system window list has
  /// and no public list gave (for example while a full-screen Space is active). `present`
  /// is the window numbers of the app in the system list, `published` the numbers that the
  /// cache already has. A found window enters the normal refresh like a created window.
  /// `done` runs on this worker's queue. It runs also when nothing was scanned.
  func scanHidden(
    present: Set<UInt32>, published: Set<UInt32>, forgetGhosts: Bool,
    done: @escaping @Sendable (HiddenScanSummary) -> Void
  ) {
    queue.async { [self] in
      guard !stopped, hiddenScan == nil, privateAX.canBuildElements else {
        done(.skipped)
        return
      }
      hiddenState = hiddenState.pruned(present: present)
      if forgetGhosts { hiddenState = hiddenState.clearingGhosts() }
      let wanted = hiddenState.wanted(present: present, published: published)
      guard !wanted.isEmpty else {
        done(.skipped)
        return
      }
      hiddenScan = (HiddenScanCursor(state: hiddenState, wanted: wanted), wanted)
      continueHiddenScan(present: present, published: published, done: done)
    }
  }

  private func continueHiddenScan(
    present: Set<UInt32>, published: Set<UInt32>,
    done: @escaping @Sendable (HiddenScanSummary) -> Void
  ) {
    guard !stopped, var scan = hiddenScan else {
      hiddenScan = nil
      done(.skipped)
      return
    }
    for _ in 0..<Self.scanChunk {
      guard let id = scan.cursor.nextID else { break }
      scan.cursor.consume(probeHiddenElement(id))
    }
    hiddenScan = scan
    guard scan.cursor.end != nil else {
      queue.async { [self] in
        continueHiddenScan(present: present, published: published, done: done)
      }
      return
    }
    hiddenScan = nil
    hiddenState = hiddenState.finishing(scan.cursor, wanted: scan.wanted)
    for window in scan.cursor.found {
      hiddenElements.append((window.number, window.element))
      created = SpaceRefresh.appendingDistinct(window.element, to: created) { CFEqual($0, $1) }
    }
    if !scan.cursor.found.isEmpty { requestRefresh() }
    retryBusyHiddenScan(scan.cursor.end, present: present, published: published)
    done(HiddenScanSummary(scanned: true, windows: scan.cursor.found.count))
  }

  /// A busy app stopped the scan: try again later, at most 3 times in a row.
  private func retryBusyHiddenScan(
    _ end: HiddenScanEnd?, present: Set<UInt32>, published: Set<UInt32>
  ) {
    guard end == .busy else {
      hiddenBusyRounds.reset()
      return
    }
    guard let round = hiddenBusyRounds.upcoming else { return }
    hiddenBusyRounds.consume()
    let delay = RefreshBackoff.delayMilliseconds(afterFailures: round)
    queue.asyncAfter(deadline: .now() + .milliseconds(delay)) { [self] in
      scanHidden(present: present, published: published, forgetGhosts: false) { _ in }
    }
  }

  /// Builds the element for one id and reads the public attributes that the acceptance
  /// rule needs. A busy app (-25204) stops the scan. An invalid element (-25202) is empty.
  private func probeHiddenElement(_ id: UInt64) -> HiddenProbe<AXUIElement> {
    guard let element = privateAX.element(pid: pid, id: id) else { return .noElement }
    AXUIElementSetMessagingTimeout(element, Self.timeout)
    var role: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
    switch code {
    case .success: break
    case .invalidUIElement: return .invalid
    case .cannotComplete: return .busy
    default: role = nil
    }
    let roleName = role as? String
    let subrole =
      roleName == WindowRules.windowRole ? string(element, kAXSubroleAttribute).value : nil
    return .read(
      HiddenRead(
        element: element, windowNumber: privateAX.windowNumber(of: element), role: roleName,
        subrole: subrole))
  }

  /// A hidden window that the refresh dropped (invalid element, destroyed) leaves the map,
  /// so a later scan can find it again when the system list still has it.
  private func forgetDroppedHiddenWindows(_ entries: [(element: AXUIElement, id: UInt64)]) {
    let dropped = hiddenElements.filter { hidden in
      !entries.contains { CFEqual($0.element, hidden.element) }
    }
    guard !dropped.isEmpty else { return }
    hiddenElements.removeAll { hidden in dropped.contains { $0.number == hidden.number } }
    hiddenState = hiddenState.removing(numbers: dropped.map(\.number))
  }

  /// Stage 2 of the focus of a window that only the private call gave. See `HiddenFocusPlan`.
  private func beginHiddenFocus(_ window: AXUIElement, number: UInt32) {
    hiddenFocusTarget = (window, number)
    hiddenFocusPlan = HiddenFocusPlan()
    hiddenFocusAct(hiddenFocusPlan.first, generation: focusGeneration)
  }

  private func hiddenFocusAct(_ action: HiddenFocusPlan.Action, generation: Int) {
    guard generation == focusGeneration, !stopped, hiddenFocusTarget != nil else { return }
    let delay: (Int) -> DispatchTime = { .now() + .milliseconds($0) }
    switch action {
    case .pollWindow(let milliseconds):
      queue.asyncAfter(deadline: delay(milliseconds)) { [self] in
        guard generation == focusGeneration, let target = hiddenFocusTarget else { return }
        let onScreen = WindowStackOrder.onScreenFrontToBack().contains(target.number)
        hiddenFocusAct(hiddenFocusPlan.windowPolled(onScreen: onScreen), generation: generation)
      }
    case .runStageTwo(_, let milliseconds):
      queue.asyncAfter(deadline: delay(milliseconds)) { [self] in
        guard generation == focusGeneration, let target = hiddenFocusTarget else { return }
        runHiddenStageTwo(target.element)
        hiddenFocusAct(hiddenFocusPlan.stageTwoRan(), generation: generation)
      }
    case .verify(let milliseconds):
      queue.asyncAfter(deadline: delay(milliseconds)) { [self] in
        guard generation == focusGeneration, let target = hiddenFocusTarget else { return }
        let focused = isFocusedAndFrontmost(target.element)
        hiddenFocusAct(hiddenFocusPlan.verified(focused), generation: generation)
      }
    case .finish(let outcome):
      hiddenFocusTarget = nil
      report(.hiddenFocus(outcome))
    }
  }

  private func runHiddenStageTwo(_ window: AXUIElement) {
    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    let pid = pid
    DispatchQueue.main.async { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
  }

  private func isFocusedAndFrontmost(_ window: AXUIElement) -> Bool {
    var focused: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused)
    guard code == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
      CFEqual(focused, window)
    else { return false }
    return bool(app, kAXFrontmostAttribute).value == true
  }

  private func refresh() {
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
    if resolution.needsRetry {
      if let round = roleRounds.upcoming,
        scheduleRefresh(afterMilliseconds: RefreshBackoff.delayMilliseconds(afterFailures: round))
      {
        roleRounds.consume()
      }
    } else {
      roleRounds.reset()
    }
    report(.readSucceeded(windows: resolution.windows.count))
    deliver(pid, resolution.windows)
  }

  /// The known entry of a window, or a new entry with the next id.
  private func entry(for element: AXUIElement) -> (element: AXUIElement, id: UInt64) {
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
  private func offSpaceEntries(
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

  private static func nowMilliseconds() -> Int {
    Int(DispatchTime.now().uptimeNanoseconds / 1_000_000)
  }

  /// At most one delayed refresh is pending. A new request replaces it only when it is
  /// due earlier. Returns true when a timer was started for this request.
  @discardableResult
  private func scheduleRefresh(afterMilliseconds delay: Int) -> Bool {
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
  private func retryLater(_ result: AXError) {
    guard !stopped else { return }
    failures += 1
    report(.readFailed(code: result.rawValue, attempt: failures))
    let delay = RefreshBackoff.delayMilliseconds(afterFailures: failures)
    if failures == RefreshBackoff.unresponsiveThreshold {
      report(.unresponsive(code: result.rawValue))
    }
    scheduleRefresh(afterMilliseconds: delay)
  }

  /// Subscribes to the names that are still pending. Failures that can heal stay pending.
  private func subscribe(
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

  private func resubscribe() {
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

  /// Reads the role, title, minimized flag, subrole and window number of one window.
  private func readWindow(_ element: AXUIElement, id: UInt64) -> WindowRoleRead {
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

  private func string(_ element: AXUIElement, _ attribute: String) -> (
    value: String?, code: Int32
  ) {
    var value: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (code == .success ? value as? String : nil, code.rawValue)
  }

  private func bool(_ element: AXUIElement, _ attribute: String) -> (value: Bool?, code: Int32) {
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
