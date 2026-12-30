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

  // MARK: per-setup memory

  func testSetupKeyIsSortedAndOrderIndependent() {
    XCTAssertEqual(DisplaySetup.key([c, a, b]), "A,B,C")
    XCTAssertNotEqual(DisplaySetup.key([a, a, b]), DisplaySetup.key([a, b]))
    XCTAssertEqual(DisplaySetup.key([a, b, a]), "A,A,B")
    XCTAssertEqual(DisplaySetup.key([]), "")
  }

  func testUnknownSetupIsActive() {
    XCTAssertEqual(DisplayChoiceMemory().choice(for: "A,B"), .active)
  }

  func testEachSetupKeepsItsOwnChoice() {
    var memory = DisplayChoiceMemory()
    memory.set(.display(b), name: "Office", for: "A,B")
    memory.set(.main, name: nil, for: "A")
    XCTAssertEqual(memory.choice(for: "A,B"), .display(b))
    XCTAssertEqual(memory.name(for: "A,B"), "Office")
    XCTAssertEqual(memory.choice(for: "A"), .main)
    XCTAssertEqual(memory.choice(for: "C"), .active)
  }

  func testChoosingActiveRemovesTheEntry() {
    var memory = DisplayChoiceMemory()
    memory.set(.main, name: nil, for: "A")
    memory.set(.active, name: nil, for: "A")
    XCTAssertTrue(memory.entries.isEmpty)
  }

  func testMemoryIsBoundedAndEvictsOldest() {
    var memory = DisplayChoiceMemory()
    for index in 0..<(DisplayChoiceMemory.limit + 5) {
      memory.set(.main, name: nil, for: "setup\(index)")
    }
    XCTAssertEqual(memory.entries.count, DisplayChoiceMemory.limit)
    XCTAssertEqual(memory.choice(for: "setup0"), .active)
    XCTAssertEqual(memory.choice(for: "setup\(DisplayChoiceMemory.limit + 4)"), .main)
  }

  func testSettingAgainMovesToFrontAndSurvivesEviction() {
    var memory = DisplayChoiceMemory()
    memory.set(.main, name: nil, for: "keep")
    for index in 0..<(DisplayChoiceMemory.limit - 1) {
      memory.set(.main, name: nil, for: "s\(index)")
    }
    memory.set(.display(a), name: "X", for: "keep")
    memory.set(.main, name: nil, for: "new")
    XCTAssertEqual(memory.choice(for: "keep"), .display(a))
  }

  func testForgetOthersKeepsOnlyCurrentSetup() {
    var memory = DisplayChoiceMemory()
    memory.set(.main, name: nil, for: "A")
    memory.set(.display(b), name: "B", for: "A,B")
    XCTAssertTrue(memory.hasOtherSetups(than: "A"))
    memory.forgetOthers(keeping: "A")
    XCTAssertEqual(memory.choice(for: "A"), .main)
    XCTAssertEqual(memory.choice(for: "A,B"), .active)
    XCTAssertFalse(memory.hasOtherSetups(than: "A"))
  }

  func testSettingPersistsInDefaults() throws {
    let suite = "PanelDisplayTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let setting = PanelDisplaySetting(defaults: defaults)
    XCTAssertEqual(setting.choice(for: "A"), .active)
    setting.set(.display(b), name: "Office", for: "A,B")
    setting.set(.main, name: nil, for: "A")
    let reloaded = PanelDisplaySetting(defaults: defaults)
    XCTAssertEqual(reloaded.choice(for: "A,B"), .display(b))
    XCTAssertEqual(reloaded.lastName(for: "A,B"), "Office")
    reloaded.forgetOthers(keeping: "A")
    XCTAssertEqual(reloaded.choice(for: "A,B"), .active)
    XCTAssertEqual(reloaded.choice(for: "A"), .main)
  }

  func testCorruptStoredDataGivesDefault() throws {
    let suite = "PanelDisplayTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(Data("nope".utf8), forKey: "panelDisplayChoices")
    XCTAssertEqual(PanelDisplaySetting(defaults: defaults).choice(for: "A"), .active)
  }
}
