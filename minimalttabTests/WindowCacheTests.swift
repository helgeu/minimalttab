import XCTest

@testable import minimalttab

final class WindowCacheTests: XCTestCase {
  private let app = AppRecord(pid: 10, bundleID: "com.example.a", appName: "Alpha", isHidden: false)
  private let appC = AppRecord(
    pid: 30, bundleID: "com.example.c", appName: "Gamma", isHidden: false)

  private func window(
    _ id: UInt64, pid: Int32 = 10, title: String = "T", role: String? = "AXWindow",
    subrole: String? = "AXStandardWindow"
  ) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "", title: title,
      isMinimized: false, isAppHidden: false, role: role, subrole: subrole)
  }

  private func cache(_ changes: WindowChange...) -> WindowCache {
    changes.reduce(WindowCache()) { apply($0, $1) }
  }

  // MARK: filter

  func testStandardWindowIsSwitchable() {
    XCTAssertTrue(WindowRules.isSwitchable(window(1)))
  }

  func testMissingSubroleIsSwitchable() {
    XCTAssertTrue(WindowRules.isSwitchable(window(1, subrole: nil)))
  }

  func testDialogAndFloatingAreNotSwitchable() {
    XCTAssertFalse(WindowRules.isSwitchable(window(1, subrole: "AXDialog")))
    XCTAssertFalse(WindowRules.isSwitchable(window(1, subrole: "AXFloatingWindow")))
    XCTAssertFalse(WindowRules.isSwitchable(window(1, subrole: "AXSystemDialog")))
  }

  func testNonWindowRoleIsNotSwitchable() {
    XCTAssertFalse(WindowRules.isSwitchable(window(1, role: "AXSheet")))
    XCTAssertFalse(WindowRules.isSwitchable(window(1, role: nil)))
  }

  func testDisplayTitleFallsBackToAppName() {
    var w = window(1, title: "")
    w.appName = "Alpha"
    XCTAssertEqual(WindowRules.displayTitle(w), "Alpha")
    w.title = "Doc"
    XCTAssertEqual(WindowRules.displayTitle(w), "Doc")
  }

  // MARK: reducer

  func testLaunchAndTerminate() {
    let launched = cache(.appLaunched(app))
    XCTAssertEqual(launched.apps[10], app)
    XCTAssertEqual(apply(launched, .appTerminated(pid: 10)), WindowCache())
  }

  func testTerminateRemovesOnlyThatAppsWindows() {
    let other = AppRecord(pid: 20, bundleID: nil, appName: "Beta", isHidden: false)
    let c = cache(
      .appLaunched(app), .appLaunched(other),
      .windowsReplaced(pid: 10, [window(1)]), .windowsReplaced(pid: 20, [window(2, pid: 20)]))
    let after = apply(c, .appTerminated(pid: 10))
    XCTAssertEqual(after.windows.map(\.id), [2])
  }

  func testReplaceStampsAppFieldsAndFilters() {
    let c = cache(
      .appLaunched(app),
      .windowsReplaced(pid: 10, [window(1), window(2, subrole: "AXDialog")]))
    XCTAssertEqual(c.windows.map(\.id), [1])
    XCTAssertEqual(c.windows.first?.appName, "Alpha")
    XCTAssertEqual(c.windows.first?.bundleID, "com.example.a")
  }

  func testReplaceDropsOldWindowsOfSameApp() {
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1), window(2)]),
      .windowsReplaced(pid: 10, [window(2)]))
    XCTAssertEqual(c.windows.map(\.id), [2])
  }

  func testReplaceForUnknownAppIsIgnored() {
    XCTAssertEqual(cache(.windowsReplaced(pid: 10, [window(1)])), WindowCache())
  }

  func testReplaceIgnoresWindowsOfOtherPid() {
    let c = cache(.appLaunched(app), .windowsReplaced(pid: 10, [window(1, pid: 99)]))
    XCTAssertTrue(c.windows.isEmpty)
  }

  func testHideAndUnhideApp() {
    let base = cache(.appLaunched(app), .windowsReplaced(pid: 10, [window(1)]))
    let hidden = apply(base, .appHidden(pid: 10))
    XCTAssertEqual(hidden.windows.first?.isAppHidden, true)
    XCTAssertEqual(apply(hidden, .appUnhidden(pid: 10)).windows.first?.isAppHidden, false)
  }

  func testHideUnknownAppIsIgnored() {
    XCTAssertEqual(cache(.appHidden(pid: 5)), WindowCache())
  }

  func testNewWindowListOfHiddenAppIsHidden() {
    let c = cache(.appLaunched(app), .appHidden(pid: 10), .windowsReplaced(pid: 10, [window(1)]))
    XCTAssertEqual(c.windows.first?.isAppHidden, true)
  }

  func testMinimizedWindowStaysInCache() {
    var w = window(1)
    w.isMinimized = true
    XCTAssertEqual(cache(.appLaunched(app), .windowsReplaced(pid: 10, [w])).windows.count, 1)
  }

  // macOS 27 reports the subrole AXDialog for a minimized window and for a
  // window of a hidden app. These windows must stay in the cache.
  func testMinimizedWindowWithDialogSubroleIsSwitchable() {
    var w = window(1, subrole: "AXDialog")
    w.isMinimized = true
    XCTAssertTrue(WindowRules.isSwitchable(w))
  }

  func testMinimizedWindowWithDialogSubroleStaysInCache() {
    var w = window(1, subrole: "AXDialog")
    w.isMinimized = true
    let c = cache(.appLaunched(app), .windowsReplaced(pid: 10, [w]))
    XCTAssertEqual(c.windows.map(\.id), [1])
    XCTAssertEqual(c.windows.first?.isMinimized, true)
  }

  func testWindowWithDialogSubroleOfHiddenAppStaysInCache() {
    let c = cache(
      .appLaunched(app), .appHidden(pid: 10),
      .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]))
    XCTAssertEqual(c.windows.map(\.id), [1])
    XCTAssertEqual(c.windows.first?.isAppHidden, true)
  }

  func testDialogOfVisibleAppIsStillRejected() {
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]))
    XCTAssertTrue(c.windows.isEmpty)
  }

  func testHideKeepsWindowWhenSubroleBecomesDialog() {
    let shown = cache(.appLaunched(app), .windowsReplaced(pid: 10, [window(1)]))
    let hidden = apply(shown, .appHidden(pid: 10))
    let after = apply(hidden, .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]))
    XCTAssertEqual(after.windows.map(\.id), [1])
  }

  func testSecondSeedIsANoOp() {
    var first = window(1)
    first.windowID = 101
    var second = window(2)
    second.windowID = 102
    let seeded = apply(
      cache(.appLaunched(app), .windowsReplaced(pid: 10, [first, second])),
      .seeded(frontToBack: [101, 102]))
    XCTAssertEqual(seeded.mru.order, [1, 2])
    XCTAssertTrue(seeded.isSeeded)
    XCTAssertEqual(apply(seeded, .seeded(frontToBack: [102, 101])), seeded)
  }

  // MARK: subrole memory (mtt-zp3.18)

  func testRememberedRealDialogStaysOutWhenAppHides() {
    let shown = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]))
    let hidden = apply(
      apply(shown, .appHidden(pid: 10)),
      .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]))
    XCTAssertTrue(hidden.windows.isEmpty)
  }

  func testRememberedRealDialogStaysOutWhenMinimized() {
    var minimized = window(1, subrole: "AXDialog")
    minimized.isMinimized = true
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]),
      .windowsReplaced(pid: 10, [minimized]))
    XCTAssertTrue(c.windows.isEmpty)
  }

  func testRememberedStandardWindowStaysWhenItTurnsDialog() {
    var minimized = window(1, subrole: "AXDialog")
    minimized.isMinimized = true
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1)]),
      .windowsReplaced(pid: 10, [minimized]))
    XCTAssertEqual(c.windows.map(\.id), [1])
  }

  func testRememberedMissingSubroleStaysWhenItTurnsDialog() {
    var minimized = window(1, subrole: "AXDialog")
    minimized.isMinimized = true
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: nil)]),
      .windowsReplaced(pid: 10, [minimized]))
    XCTAssertEqual(c.windows.map(\.id), [1])
  }

  func testMemoryIsDroppedWhenWindowClosesOrAppQuits() {
    let c = cache(.appLaunched(app), .windowsReplaced(pid: 10, [window(1), window(2)]))
    XCTAssertEqual(c.visibleSubroles.count, 2)
    let closed = apply(c, .windowsReplaced(pid: 10, [window(2)]))
    XCTAssertEqual(Set(closed.visibleSubroles.keys), [2])
    XCTAssertTrue(apply(closed, .appTerminated(pid: 10)).visibleSubroles.isEmpty)
  }
}

// MARK: MRU

extension WindowCacheTests {
  private func mruApp(_ pid: Int32) -> AppRecord {
    AppRecord(pid: pid, bundleID: nil, appName: "App\(pid)", isHidden: false)
  }

  private func mruWindow(_ id: UInt64, pid: Int32) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "", title: "W\(id)",
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
  }

  private func twoApps() -> WindowCache {
    [
      WindowChange.appLaunched(mruApp(10)), .appLaunched(mruApp(20)),
      .windowsReplaced(pid: 10, [mruWindow(1, pid: 10), mruWindow(2, pid: 10)]),
      .windowsReplaced(pid: 20, [mruWindow(3, pid: 20)]),
    ].reduce(WindowCache()) { apply($0, $1) }
  }

  func testNewWindowsEnterMRU() {
    XCTAssertEqual(twoApps().mru.order, [1, 2, 3])
  }

  func testFocusMovesWindowToFront() {
    let c = apply(twoApps(), .windowFocused(pid: 20, id: 3))
    XCTAssertEqual(c.orderedWindows.map(\.id), [3, 1, 2])
  }

  func testFocusAlternatesBetweenTwoWindows() {
    var c = twoApps()
    c = apply(c, .windowFocused(pid: 10, id: 1))
    c = apply(c, .windowFocused(pid: 20, id: 3))
    XCTAssertEqual(c.orderedWindows.map(\.id).prefix(2), [3, 1])
    c = apply(c, .windowFocused(pid: 10, id: 1))
    XCTAssertEqual(c.orderedWindows.map(\.id).prefix(2), [1, 3])
  }

  func testFocusOnUnknownWindowIsIgnored() {
    let before = twoApps()
    XCTAssertEqual(apply(before, .windowFocused(pid: 10, id: 99)), before)
    XCTAssertEqual(apply(before, .windowFocused(pid: 20, id: 1)), before)
  }

  func testReplaceKeepsOrderAndAppendsNewWindow() {
    var c = apply(twoApps(), .windowFocused(pid: 10, id: 2))
    c = apply(
      c,
      .windowsReplaced(
        pid: 10, [mruWindow(1, pid: 10), mruWindow(2, pid: 10), mruWindow(4, pid: 10)]))
    XCTAssertEqual(c.mru.order, [2, 1, 3, 4])
  }

  func testClosedWindowLeavesMRU() {
    let c = apply(twoApps(), .windowsReplaced(pid: 10, [mruWindow(2, pid: 10)]))
    XCTAssertEqual(c.mru.order, [2, 3])
  }

  func testTerminateRemovesAppFromMRU() {
    let c = apply(twoApps(), .appTerminated(pid: 10))
    XCTAssertEqual(c.mru.order, [3])
  }

  func testDumpListsWindowsInMRUOrder() {
    let c = apply(twoApps(), .windowFocused(pid: 20, id: 3))
    XCTAssertEqual(WindowDump.make(from: c).mru.map(\.title), ["W3", "W1", "W2"])
  }

  func testMinimizedDialogWithoutHistoryIsListed() {
    var w = window(1, subrole: "AXDialog")
    w.isMinimized = true
    let c = cache(.appLaunched(app), .windowsReplaced(pid: 10, [w]))
    XCTAssertEqual(c.windows.map(\.id), [1])
  }

  func testMemoryFollowsLatestVisibleSubrole() {
    var minimized = window(1, subrole: "AXDialog")
    minimized.isMinimized = true
    let standardThenDialog = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1)]),
      .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]),
      .windowsReplaced(pid: 10, [minimized]))
    XCTAssertTrue(standardThenDialog.windows.isEmpty)
    let dialogThenStandard = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]),
      .windowsReplaced(pid: 10, [window(1)]),
      .windowsReplaced(pid: 10, [minimized]))
    XCTAssertEqual(dialogThenStandard.windows.map(\.id), [1])
  }

  func testReusedIdWithoutHistoryUsesOldRule() {
    var minimized = window(1, subrole: "AXDialog")
    minimized.isMinimized = true
    let c = cache(
      .appLaunched(app), .windowsReplaced(pid: 10, [window(1, subrole: "AXDialog")]),
      .windowsReplaced(pid: 10, []), .windowsReplaced(pid: 10, [minimized]))
    XCTAssertEqual(c.windows.map(\.id), [1])
  }

  // MARK: never-focused windows (rule: behind used windows, in order of appearance)

  /// Windows A (1) and B (2) of app 10 were used: A first, then B. The list is [B, A].
  private func usedAB() -> WindowCache {
    cache(
      .appLaunched(app), .appLaunched(appC),
      .windowsReplaced(pid: 10, [window(1), window(2)]),
      .windowFocused(pid: 10, id: 1), .windowFocused(pid: 10, id: 2))
  }

  func testNewBackgroundWindowGoesBehindUsedWindows() {
    let c = apply(usedAB(), .windowsReplaced(pid: 30, [window(3, pid: 30)]))
    XCTAssertEqual(c.mru.order, [2, 1, 3])
  }

  func testNewWindowsKeepOrderOfAppearance() {
    let two = [window(3, pid: 30), window(4, pid: 30)]
    var c = apply(usedAB(), .windowsReplaced(pid: 30, two))
    XCTAssertEqual(c.mru.order, [2, 1, 3, 4])
    c = apply(c, .windowsReplaced(pid: 30, two + [window(5, pid: 30)]))
    XCTAssertEqual(c.mru.order, [2, 1, 3, 4, 5])
  }

  func testFocusMovesNeverFocusedWindowToFront() {
    let c = apply(
      apply(usedAB(), .windowsReplaced(pid: 30, [window(3, pid: 30)])),
      .windowFocused(pid: 30, id: 3))
    XCTAssertEqual(c.mru.order, [3, 2, 1])
  }

  func testRereadInNewOrderKeepsNeverFocusedOrder() {
    var c = apply(usedAB(), .windowsReplaced(pid: 30, [window(3, pid: 30), window(4, pid: 30)]))
    c = apply(c, .windowsReplaced(pid: 30, [window(4, pid: 30), window(3, pid: 30)]))
    XCTAssertEqual(c.mru.order, [2, 1, 3, 4])
  }
}
