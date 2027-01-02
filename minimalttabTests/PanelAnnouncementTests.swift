import XCTest

@testable import minimalttab

final class PanelAnnouncementTests: XCTestCase {
  private func row(
    _ id: UInt64, title: String = "", app: String = "Safari", selected: Bool = false,
    appOnly: Bool = false, minimized: Bool = false
  ) -> PanelRow {
    PanelRow(
      id: id, pid: 1, bundleID: nil, title: title.isEmpty ? app : title, appName: app,
      isAppOnly: appOnly, isMinimized: minimized, isAppHidden: false, isSelected: selected)
  }

  private func text(
    _ model: PanelModel, opening: Bool = true, last: UInt64? = nil
  ) -> String? {
    PanelAnnouncement.text(for: model, opening: opening, lastSelectedID: last)
  }

  func testOpenSpeaksCountAndSelection() {
    let model = PanelModel(rows: [
      row(1, title: "A"), row(2, title: "Inbox", selected: true), row(3),
    ])
    XCTAssertEqual(text(model), "Window switcher, 3 windows. Inbox, Safari, 2 of 3")
  }

  func testOpenWithOneWindowUsesSingular() {
    let model = PanelModel(rows: [row(1, title: "Inbox", selected: true)])
    XCTAssertEqual(text(model), "Window switcher, 1 window. Inbox, Safari, 1 of 1")
  }

  func testChangeSpeaksSelectionOnly() {
    let model = PanelModel(rows: [row(1, title: "A"), row(2, title: "Inbox", selected: true)])
    XCTAssertEqual(text(model, opening: false, last: 1), "Inbox, Safari, 2 of 2")
  }

  func testSameSelectionStaysSilent() {
    let model = PanelModel(rows: [row(1), row(2, selected: true)])
    XCTAssertNil(text(model, opening: false, last: 2))
  }

  func testOpenSpeaksEvenWithSameLastID() {
    let model = PanelModel(rows: [row(1), row(2, selected: true)])
    XCTAssertNotNil(text(model, opening: true, last: 2))
  }

  func testAppRowSaysNoWindow() {
    let model = PanelModel(rows: [row(1), row(2, app: "Notes", selected: true, appOnly: true)])
    XCTAssertEqual(text(model, opening: false), "Notes, no window")
  }

  func testEmptyTitleSaysAppNameOnce() {
    let model = PanelModel(rows: [row(1), row(2, selected: true)])
    XCTAssertEqual(text(model, opening: false), "Safari, 2 of 2")
  }

  func testPositionCountsRowsOutsideTheVisibleRange() {
    let model = PanelModel(
      rows: [row(5, title: "E"), row(6, title: "F", selected: true)], above: 4, below: 3)
    XCTAssertEqual(text(model, opening: false), "F, Safari, 6 of 9")
    XCTAssertEqual(text(model), "Window switcher, 9 windows. F, Safari, 6 of 9")
  }

  func testLongTitleIsShortened() {
    let long = String(repeating: "word ", count: 40)
    let model = PanelModel(rows: [row(1, title: long, selected: true)])
    let spoken = text(model, opening: false) ?? ""
    XCTAssertEqual(
      spoken, String(long.prefix(80)).trimmingCharacters(in: .whitespaces) + ", Safari, 1 of 1")
  }

  func testNoSelectionGivesNil() {
    XCTAssertNil(text(PanelModel(rows: [row(1)])))
    XCTAssertNil(text(.empty))
  }

  func testRowLabelHasTitleAppAndState() {
    XCTAssertEqual(
      PanelAnnouncement.rowLabel(row(1, title: "Inbox", minimized: true)),
      "Inbox, Safari, minimized")
    XCTAssertEqual(PanelAnnouncement.rowLabel(row(1)), "Safari")
    XCTAssertEqual(
      PanelAnnouncement.rowLabel(row(1, app: "Notes", appOnly: true)), "Notes, no window")
  }
}
