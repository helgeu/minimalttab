import XCTest

@testable import minimalttab

final class PanelDisplayTests: XCTestCase {
  private let a = DisplayID(uuid: "A")
  private let b = DisplayID(uuid: "B")
  private let c = DisplayID(uuid: "C")

  private func target(
    _ choice: DisplayChoice, connected: [DisplayID]? = nil, focused: DisplayID? = nil,
    mouse: DisplayID? = nil
  ) -> DisplayID? {
    PanelDisplay.target(
      choice: choice, connected: connected ?? [a, b, c], main: a, focused: focused, mouse: mouse)
  }

  func testActiveUsesFocusedDisplay() {
    XCTAssertEqual(target(.active, focused: b, mouse: c), b)
  }

  func testActiveWithoutFocusUsesMouse() {
    XCTAssertEqual(target(.active, mouse: c), c)
  }

  func testActiveWithDisconnectedFocusUsesMouse() {
    XCTAssertEqual(target(.active, connected: [a, c], focused: b, mouse: c), c)
  }

  func testActiveWithNothingUsesMain() {
    XCTAssertEqual(target(.active), a)
  }

  func testMainIgnoresFocusAndMouse() {
    XCTAssertEqual(target(.main, focused: b, mouse: c), a)
  }

  func testChosenDisplayWins() {
    XCTAssertEqual(target(.display(b), focused: c, mouse: c), b)
  }

  func testMissingChosenDisplayFallsBackToMain() {
    XCTAssertEqual(target(.display(b), connected: [a, c], mouse: c), a)
  }

  func testNoMainFallsBackToMouseThenFirst() {
    XCTAssertEqual(
      PanelDisplay.target(
        choice: .main, connected: [b, c], main: nil, focused: nil, mouse: c), c)
    XCTAssertEqual(
      PanelDisplay.target(
        choice: .main, connected: [b, c], main: nil, focused: nil, mouse: nil), b)
  }

  func testNoDisplaysGivesNil() {
    XCTAssertNil(
      PanelDisplay.target(choice: .active, connected: [], main: nil, focused: nil, mouse: nil))
  }

  func testStoredRoundTrip() {
    for choice in [DisplayChoice.active, .main, .display(a)] {
      XCTAssertEqual(DisplayChoice(stored: choice.stored), choice)
    }
    XCTAssertEqual(DisplayChoice(stored: nil), .active)
    XCTAssertEqual(DisplayChoice(stored: "junk"), .active)
    XCTAssertEqual(DisplayChoice(stored: "display:"), .active)
  }

  func testMenuChecksCurrentChoice() {
    let infos = [DisplayInfo(id: a, name: "Built-in"), DisplayInfo(id: b, name: "Dell")]
    let entries = PanelDisplay.menuEntries(choice: .display(b), lastName: "Dell", displays: infos)
    XCTAssertEqual(
      entries.map(\.title), ["Active display", "Main display", "Built-in", "Dell"])
    XCTAssertEqual(entries.map(\.isChecked), [false, false, false, true])
  }

  func testMenuDefaultChecksActive() {
    let entries = PanelDisplay.menuEntries(choice: .active, lastName: nil, displays: [])
    XCTAssertEqual(entries.map(\.isChecked), [true, false])
  }

  func testMenuShowsMissingChosenDisplay() {
    let infos = [DisplayInfo(id: a, name: "Built-in")]
    let entries = PanelDisplay.menuEntries(choice: .display(b), lastName: "Dell", displays: infos)
    XCTAssertEqual(entries.last?.title, "Dell (not connected)")
    XCTAssertEqual(entries.last?.isChecked, true)
    XCTAssertEqual(entries.filter(\.isChecked).count, 1)
  }

  func testMenuMissingWithoutNameUsesPlaceholder() {
    let entries = PanelDisplay.menuEntries(choice: .display(b), lastName: nil, displays: [])
    XCTAssertEqual(entries.last?.title, "Unknown display (not connected)")
  }
}
