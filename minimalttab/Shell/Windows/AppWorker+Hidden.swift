import AppKit
import ApplicationServices
import Foundation

/// The scan for windows that only `PrivateAX` gives, and the focus of such a window.
extension AppWorker {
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

  func continueHiddenScan(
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
  func retryBusyHiddenScan(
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
  func probeHiddenElement(_ id: UInt64) -> HiddenProbe<AXUIElement> {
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
  func forgetDroppedHiddenWindows(_ entries: [(element: AXUIElement, id: UInt64)]) {
    let dropped = hiddenElements.filter { hidden in
      !entries.contains { CFEqual($0.element, hidden.element) }
    }
    guard !dropped.isEmpty else { return }
    hiddenElements.removeAll { hidden in dropped.contains { $0.number == hidden.number } }
    hiddenState = hiddenState.removing(numbers: dropped.map(\.number))
  }

  /// Stage 2 of the focus of a window that only the private call gave. See `HiddenFocusPlan`.
  func beginHiddenFocus(_ window: AXUIElement, number: UInt32) {
    hiddenFocusTarget = (window, number)
    hiddenFocusPlan = HiddenFocusPlan()
    hiddenFocusAct(hiddenFocusPlan.first, generation: focusGeneration)
  }

  func hiddenFocusAct(_ action: HiddenFocusPlan.Action, generation: Int) {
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

  func runHiddenStageTwo(_ window: AXUIElement) {
    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    let pid = pid
    DispatchQueue.main.async { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
  }

  func isFocusedAndFrontmost(_ window: AXUIElement) -> Bool {
    var focused: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused)
    guard code == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
      CFEqual(focused, window)
    else { return false }
    return bool(app, kAXFrontmostAttribute).value == true
  }
}
