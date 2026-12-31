import XCTest

@testable import minimalttab

final class SwitcherPanelModelTests: XCTestCase {
  private func window(
    _ id: UInt64, pid: Int32 = 1, title: String = "", minimized: Bool = false, hidden: Bool = false
  ) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "App\(pid)", title: title,
      isMinimized: minimized, isAppHidden: hidden, role: "AXWindow", subrole: "AXStandardWindow")
  }

  func testFirstTabSelectsSecondWindow() {
    let list = [window(1), window(2), window(3)]
    XCTAssertEqual(SwitcherList.target(in: list, step: 1)?.id, 2)
  }

  func testTargetWrapsBothWays() {
    let list = [window(1), window(2), window(3)]
    XCTAssertEqual(SwitcherList.target(in: list, step: 3)?.id, 1)
    XCTAssertEqual(SwitcherList.target(in: list, step: 4)?.id, 2)
    XCTAssertEqual(SwitcherList.target(in: list, step: -1)?.id, 3)
  }

  func testTargetOfSingleWindowIsThatWindow() {
    XCTAssertEqual(SwitcherList.target(in: [window(7)], step: 1)?.id, 7)
  }

  func testTargetOfEmptyListIsNil() {
    XCTAssertNil(SwitcherList.target(in: [], step: 1))
  }

  func testModelMarksOnlySelectedRow() {
    let model = SwitcherList.model(windows: [window(1), window(2), window(3)], step: 1)
    XCTAssertEqual(model.rows.map(\.isSelected), [false, true, false])
  }

  func testModelUsesAppNameForEmptyTitle() {
    let model = SwitcherList.model(
      windows: [window(1, pid: 5, title: ""), window(2, title: "Doc")], step: 0)
    XCTAssertEqual(model.rows.map(\.title), ["App5", "Doc"])
  }

  func testModelCarriesMinimizedAndHiddenFlags() {
    let model = SwitcherList.model(
      windows: [window(1, minimized: true), window(2, hidden: true)], step: 0)
    XCTAssertEqual(model.rows.map(\.isMinimized), [true, false])
    XCTAssertEqual(model.rows.map(\.isAppHidden), [false, true])
  }

  func testModelOfEmptyListIsEmpty() {
    XCTAssertEqual(SwitcherList.model(windows: [], step: 1), .empty)
  }

  func testLongListShowsOnlyMaxRowsAroundSelection() {
    let list = (1...30).map { window(UInt64($0)) }
    let model = SwitcherList.model(windows: list, step: 15, maxRows: 10)
    XCTAssertEqual(model.rows.count, 10)
    XCTAssertEqual(model.rows.first(where: \.isSelected)?.id, 16)
  }

  func testVisibleRangeClampsAtBothEnds() {
    XCTAssertEqual(SwitcherList.visibleRange(count: 30, selected: 0, maxRows: 10), 0..<10)
    XCTAssertEqual(SwitcherList.visibleRange(count: 30, selected: 29, maxRows: 10), 20..<30)
    XCTAssertEqual(SwitcherList.visibleRange(count: 5, selected: 2, maxRows: 10), 0..<5)
  }

  func testModelCountsWindowsAboveAndBelow() {
    let list = (1...30).map { window(UInt64($0)) }
    let top = SwitcherList.model(windows: list, step: 0, maxRows: 10)
    XCTAssertEqual([top.above, top.below], [0, 20])
    let middle = SwitcherList.model(windows: list, step: 15, maxRows: 10)
    XCTAssertEqual([middle.above, middle.below], [10, 10])
    let bottom = SwitcherList.model(windows: list, step: 29, maxRows: 10)
    XCTAssertEqual([bottom.above, bottom.below], [20, 0])
  }

  func testWrapMovesTheVisibleRangeToTheOtherEnd() {
    let list = (1...30).map { window(UInt64($0)) }
    let wrapped = SwitcherList.model(windows: list, step: 30, maxRows: 10)
    XCTAssertEqual([wrapped.above, wrapped.below], [0, 20])
    let back = SwitcherList.model(windows: list, step: -1, maxRows: 10)
    XCTAssertEqual([back.above, back.below], [20, 0])
  }

  func testNoIndicatorCountsWhenListFitsTheCap() {
    let list = (1...10).map { window(UInt64($0)) }
    let model = SwitcherList.model(windows: list, step: 5, maxRows: 10)
    XCTAssertEqual([model.rows.count, model.above, model.below], [10, 0, 0])
  }

  func testMaxRowsFromScreenHeight() {
    let row = PanelMetrics.rowHeight + PanelMetrics.rowSpacing
    XCTAssertEqual(PanelMetrics.maxRows(screenVisibleHeight: nil), 12)
    let short = PanelMetrics.maxRows(screenVisibleHeight: 400)
    XCTAssertEqual(short, Int((400 - PanelMetrics.chrome) / row))
    XCTAssertLessThan(short, 12)
    XCTAssertEqual(PanelMetrics.maxRows(screenVisibleHeight: 1), 1)
    XCTAssertEqual(PanelMetrics.maxRows(screenVisibleHeight: 600), 12)
    XCTAssertEqual(
      PanelMetrics.maxRows(screenVisibleHeight: 1000, rowHeight: 38, chrome: 60), 19)
    XCTAssertEqual(
      PanelMetrics.maxRows(screenVisibleHeight: 500, rowHeight: row, chrome: 0), 12)
    let tall = PanelMetrics.maxRows(screenVisibleHeight: 1415)
    XCTAssertEqual(tall, Int((1415 * 0.8 - PanelMetrics.chrome) / row))
    XCTAssertEqual(PanelMetrics.maxRows(screenVisibleHeight: 1000, rowHeight: 0), 12)
  }

  func testShortDisplayFrameStaysInsideTheScreen() {
    for height in [300.0, 400, 600, 700, 1000] {
      let rows = PanelMetrics.maxRows(screenVisibleHeight: height)
      let frame = PanelMetrics.height(rows: rows, indicators: 2)
      XCTAssertLessThanOrEqual(frame, height, "height \(height)")
      XCTAssertTrue(rows <= 12 || frame <= height * PanelMetrics.heightShare, "height \(height)")
    }
  }

  func testEverySystemInterruptionResetsWithoutCommitWhenOptionIsUp() {
    for reason in SystemInterruption.allCases {
      let event = reason.event(optionHeld: false)
      XCTAssertEqual(event, .reset)
      let (state, effects) = reduce(.active(step: 3), event ?? .optionReleased)
      XCTAssertEqual(state, .idle)
      XCTAssertEqual(effects, [.hide])
    }
  }

  func testSleepAndUserSwitchResetEvenWhenOptionIsHeld() {
    for reason in [SystemInterruption.sessionResigned, .screensSleep, .systemSleep] {
      XCTAssertEqual(reason.event(optionHeld: true), .reset)
    }
  }

  func testWakeAndSessionActiveKeepThePanelWhenOptionIsHeld() {
    for reason in [SystemInterruption.sessionBecameActive, .screensWake] {
      XCTAssertNil(reason.event(optionHeld: true))
    }
  }

  func testFocusPlanForNormalWindow() {
    XCTAssertEqual(focusPlan(for: window(1)), [.raise, .makeMain, .activateApp])
  }

  func testFocusPlanUnminimizesBeforeRaise() {
    XCTAssertEqual(
      focusPlan(for: window(1, minimized: true)), [.unminimize, .raise, .makeMain, .activateApp])
  }

  func testFocusPlanUnhidesFirst() {
    XCTAssertEqual(
      focusPlan(for: window(1, minimized: true, hidden: true)),
      [.unhideApp, .unminimize, .raise, .makeMain, .activateApp])
  }

  func testIconSourcesPreferRunningAppThenBundleIDThenSymbol() {
    XCTAssertEqual(
      PanelIconSource.sources(pid: 42, bundleID: "com.apple.Notes"),
      [.runningApp(pid: 42), .bundleID("com.apple.Notes"), .symbol])
  }

  func testIconSourcesPidZeroFallsThroughToBundleID() {
    XCTAssertEqual(
      PanelIconSource.sources(pid: 0, bundleID: "com.apple.Notes"),
      [.bundleID("com.apple.Notes"), .symbol])
  }

  func testIconSourcesWithoutBundleIDEndInSymbol() {
    XCTAssertEqual(PanelIconSource.sources(pid: 0, bundleID: nil), [.symbol])
    XCTAssertEqual(PanelIconSource.sources(pid: 7, bundleID: ""), [.runningApp(pid: 7), .symbol])
  }

  func testModelCopiesBundleID() {
    let info = WindowInfo(
      id: 1, windowID: nil, pid: 0, bundleID: "com.apple.Notes", appName: "Notes", title: "",
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
    let model = SwitcherList.model(windows: [info, window(2)], step: 0)
    XCTAssertEqual(model.rows.first?.bundleID, "com.apple.Notes")
  }
}
