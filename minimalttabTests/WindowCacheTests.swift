import XCTest

@testable import minimalttab

final class WindowCacheTests: XCTestCase {
  private let app = AppRecord(pid: 10, bundleID: "com.example.a", appName: "Alpha", isHidden: false)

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

  func testCreateAddsAndDestroyRemoves() {
    let c = cache(.appLaunched(app), .windowCreated(window(1)))
    XCTAssertEqual(c.windows.map(\.id), [1])
    XCTAssertTrue(apply(c, .windowDestroyed(id: 1)).windows.isEmpty)
  }

  func testCreateTwiceKeepsOneWindow() {
    let c = cache(.appLaunched(app), .windowCreated(window(1)), .windowCreated(window(1)))
    XCTAssertEqual(c.windows.count, 1)
  }

  func testCreateNonSwitchableIsIgnored() {
    let c = cache(.appLaunched(app), .windowCreated(window(1, subrole: "AXDialog")))
    XCTAssertTrue(c.windows.isEmpty)
  }

  func testCreateForUnknownAppIsIgnored() {
    XCTAssertTrue(cache(.windowCreated(window(1))).windows.isEmpty)
  }

  func testTitleAndMinimizedChange() {
    let base = cache(.appLaunched(app), .windowCreated(window(1)), .windowCreated(window(2)))
    let c = apply(
      apply(base, .titleChanged(id: 1, title: "New")), .minimizedChanged(id: 1, isMinimized: true))
    XCTAssertEqual(c.windows.first { $0.id == 1 }?.title, "New")
    XCTAssertEqual(c.windows.first { $0.id == 1 }?.isMinimized, true)
    XCTAssertEqual(c.windows.first { $0.id == 2 }?.title, "T")
    XCTAssertEqual(c.windows.first { $0.id == 2 }?.isMinimized, false)
  }

  func testChangeForUnknownWindowIsIgnored() {
    let base = cache(.appLaunched(app), .windowCreated(window(1)))
    XCTAssertEqual(apply(base, .titleChanged(id: 9, title: "x")), base)
    XCTAssertEqual(apply(base, .windowDestroyed(id: 9)), base)
  }

  func testHideAndUnhideApp() {
    let base = cache(.appLaunched(app), .windowCreated(window(1)))
    let hidden = apply(base, .appHidden(pid: 10))
    XCTAssertEqual(hidden.windows.first?.isAppHidden, true)
    XCTAssertEqual(apply(hidden, .appUnhidden(pid: 10)).windows.first?.isAppHidden, false)
  }

  func testNewWindowOfHiddenAppIsHidden() {
    let c = cache(.appLaunched(app), .appHidden(pid: 10), .windowCreated(window(1)))
    XCTAssertEqual(c.windows.first?.isAppHidden, true)
  }

  func testHideUnknownAppIsIgnored() {
    XCTAssertEqual(cache(.appHidden(pid: 5)), WindowCache())
  }

  func testMinimizedWindowStaysInCache() {
    var w = window(1)
    w.isMinimized = true
    XCTAssertEqual(cache(.appLaunched(app), .windowCreated(w)).windows.count, 1)
  }
}
