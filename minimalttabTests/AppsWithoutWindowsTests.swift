import AppKit
import XCTest

@testable import minimalttab

final class AppsWithoutWindowsTests: XCTestCase {
  private func app(_ pid: Int32, hidden: Bool = false) -> AppRecord {
    AppRecord(pid: pid, bundleID: "com.example.\(pid)", appName: "App\(pid)", isHidden: hidden)
  }

  private func window(_ id: UInt64, pid: Int32) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "", title: "W\(id)",
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
  }

  /// App 10 has windows 1 and 2, app 20 has window 3, apps 30 and 40 have no window.
  private func cache(_ extra: WindowChange...) -> WindowCache {
    ([
      .appLaunched(app(10)), .appLaunched(app(20)), .appLaunched(app(30)), .appLaunched(app(40)),
      .windowsReplaced(pid: 10, [window(1, pid: 10), window(2, pid: 10)]),
      .windowsReplaced(pid: 20, [window(3, pid: 20)]),
    ] + extra).reduce(WindowCache()) { apply($0, $1) }
  }

  // MARK: list builder

  func testOffListsWindowsOnly() {
    let list = cache().panelList(includeAppsWithoutWindows: false)
    XCTAssertEqual(list.map(\.id), [1, 2, 3])
    XCTAssertEqual(list, cache().orderedWindows)
  }

  func testOnAddsOneRowPerAppWithoutWindowAfterTheWindows() {
    let list = cache().panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.map(\.pid), [10, 10, 20, 30, 40])
    XCTAssertEqual(list.map(\.isAppOnly), [false, false, false, true, true])
  }

  func testOnWithNoAppWithoutWindowEqualsOff() {
    let all = cache(
      .windowsReplaced(pid: 30, [window(5, pid: 30)]),
      .windowsReplaced(pid: 40, [window(6, pid: 40)]))
    XCTAssertEqual(
      all.panelList(includeAppsWithoutWindows: true),
      all.panelList(includeAppsWithoutWindows: false))
  }

  func testAppRowHasAppNameAsTitleAndItsIcon() throws {
    let row = try XCTUnwrap(
      cache().panelList(includeAppsWithoutWindows: true).first { $0.pid == 30 })
    XCTAssertEqual(WindowRules.displayTitle(row), "App30")
    XCTAssertEqual(row.bundleID, "com.example.30")
    XCTAssertFalse(row.isMinimized)
  }

  func testHiddenAppRowIsMarkedHidden() throws {
    let hidden = cache(.appHidden(pid: 30))
    let row = try XCTUnwrap(
      hidden.panelList(includeAppsWithoutWindows: true).first { $0.pid == 30 })
    XCTAssertTrue(row.isAppHidden)
  }

  func testAppRowsFollowAppActivationOrder() {
    let list = cache(.appActivated(pid: 40)).panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.suffix(2).map(\.pid), [40, 30])
    let again = apply(cache(.appActivated(pid: 40)), .appActivated(pid: 30))
      .panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(again.suffix(2).map(\.pid), [30, 40])
  }

  func testAppRowsWithoutActivationKeepLaunchOrder() {
    let list = cache().panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.suffix(2).map(\.pid), [30, 40])
  }

  func testWindowsKeepTheirOrderWhenAnAppIsActivated() {
    let list = cache(.windowFocused(pid: 20, id: 3), .appActivated(pid: 40))
      .panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.prefix(3).map(\.id), [3, 1, 2])
  }

  func testAppLeavesTheRowsWhenItOpensAWindow() {
    let list = cache(.windowsReplaced(pid: 30, [window(5, pid: 30)]))
      .panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.filter(\.isAppOnly).map(\.pid), [40])
    XCTAssertTrue(list.contains { $0.id == 5 && !$0.isAppOnly })
  }

  func testAppGetsARowWhenItsLastWindowCloses() {
    let list = cache(.windowsReplaced(pid: 20, []))
      .panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.filter(\.isAppOnly).map(\.pid), [20, 30, 40])
  }

  func testAppWithOnlyRejectedWindowsGetsARow() {
    let dialog = WindowInfo(
      id: 9, windowID: nil, pid: 30, bundleID: nil, appName: "", title: "",
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXDialog")
    let list = cache(.windowsReplaced(pid: 30, [dialog]))
      .panelList(includeAppsWithoutWindows: true)
    XCTAssertTrue(list.contains { $0.pid == 30 && $0.isAppOnly })
  }

  func testTerminatedAppHasNoRow() {
    let list = cache(.appTerminated(pid: 30)).panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(list.filter(\.isAppOnly).map(\.pid), [40])
  }

  func testEmptyCacheGivesEmptyList() {
    XCTAssertTrue(WindowCache().panelList(includeAppsWithoutWindows: true).isEmpty)
  }

  func testAppRowIDNeverEqualsAWindowID() {
    let ids = cache().panelList(includeAppsWithoutWindows: true).map(\.id)
    XCTAssertEqual(Set(ids).count, ids.count)
    XCTAssertEqual(WindowInfo.appOnly(app(30)).id, UInt64(30) << 32)
  }

  func testActivationOfUnknownAppChangesNothing() {
    let before = cache()
    XCTAssertEqual(apply(before, .appActivated(pid: 99)), before)
  }

  // MARK: selection

  func testAppRowFocusPlanIsTheReopenStep() {
    XCTAssertEqual(focusPlan(for: .appOnly(app(30))), [.reopenApp])
    XCTAssertFalse(FocusStep.reopenApp.usesAccessibility)
  }

  func testHiddenAppRowFocusPlanUnhidesFirst() {
    XCTAssertEqual(focusPlan(for: .appOnly(app(30, hidden: true))), [.unhideApp, .reopenApp])
  }

  func testAppRowIsTheCommitTarget() {
    let list = cache().panelList(includeAppsWithoutWindows: true)
    XCTAssertEqual(SwitcherList.target(in: list, step: 3)?.pid, 30)
    XCTAssertEqual(SwitcherList.target(in: list, step: 3)?.isAppOnly, true)
  }

  func testPanelModelShowsAppNameForAnAppRow() {
    let list = cache().panelList(includeAppsWithoutWindows: true)
    let model = SwitcherList.model(windows: list, step: 3)
    XCTAssertEqual(model.rows.map(\.title), ["W1", "W2", "W3", "App30", "App40"])
    XCTAssertEqual(model.rows.filter(\.isSelected).map(\.title), ["App30"])
  }

  // MARK: setting

  func testSettingIsOffByDefault() throws {
    let suite = "AppsWithoutWindowsTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertFalse(AppsWithoutWindowsSetting(defaults: defaults).isOn)
  }

  func testSettingPersistsInDefaults() throws {
    let suite = "AppsWithoutWindowsTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    AppsWithoutWindowsSetting(defaults: defaults).isOn = true
    XCTAssertTrue(AppsWithoutWindowsSetting(defaults: defaults).isOn)
    AppsWithoutWindowsSetting(defaults: defaults).isOn = false
    XCTAssertFalse(AppsWithoutWindowsSetting(defaults: defaults).isOn)
  }
}

@MainActor
final class AppsWithoutWindowsMenuTests: XCTestCase {
  private func item(isOn: Bool) throws -> NSMenuItem {
    let selector = Selector(("noop"))
    let content = StatusMenuContent(
      version: "1.0", permission: .allowed, loginStatus: .notRegistered, displayEntries: [],
      canForgetSetups: false, showAppsWithoutWindows: isOn, updateItems: [],
      copyDiagnosticsState: .idle)
    let actions = StatusMenuActions(
      target: self, showAbout: selector, checkForUpdates: selector,
      toggleAutomaticChecks: selector, copyDiagnostics: selector, openSettings: selector,
      toggleLogin: selector, chooseDisplay: selector, forgetSetups: selector,
      toggleAppsWithoutWindows: Selector(("toggleApps")))
    let menu = makeStatusMenu(content, actions: actions)
    return try XCTUnwrap(menu.items.first { $0.title == "Show apps without windows" })
  }

  func testMenuItemIsUncheckedWhenOff() throws {
    XCTAssertEqual(try item(isOn: false).state, .off)
  }

  func testMenuItemIsCheckedWhenOn() throws {
    XCTAssertEqual(try item(isOn: true).state, .on)
  }

  func testMenuItemIsEnabledAndCallsTheToggle() throws {
    let entry = try item(isOn: false)
    XCTAssertTrue(entry.isEnabled)
    XCTAssertEqual(entry.action, Selector(("toggleApps")))
  }
}
