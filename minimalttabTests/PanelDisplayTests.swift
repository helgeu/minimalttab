import XCTest

@testable import minimalttab

final class PanelDisplayTests: XCTestCase {
  private let displayA = DisplayID(uuid: "A")
  private let displayB = DisplayID(uuid: "B")
  private let displayC = DisplayID(uuid: "C")

  private func target(
    _ choice: DisplayChoice, connected: [DisplayID]? = nil, focused: DisplayID? = nil,
    mouse: DisplayID? = nil
  ) -> DisplayID? {
    PanelDisplay.target(
      choice: choice, connected: connected ?? [displayA, displayB, displayC], main: displayA,
      focused: focused, mouse: mouse)
  }

  func testActiveUsesFocusedDisplay() {
    XCTAssertEqual(target(.active, focused: displayB, mouse: displayC), displayB)
  }

  func testActiveWithoutFocusUsesMouse() {
    XCTAssertEqual(target(.active, mouse: displayC), displayC)
  }

  func testActiveWithDisconnectedFocusUsesMouse() {
    XCTAssertEqual(
      target(.active, connected: [displayA, displayC], focused: displayB, mouse: displayC), displayC
    )
  }

  func testActiveWithNothingUsesMain() {
    XCTAssertEqual(target(.active), displayA)
  }

  func testMainIgnoresFocusAndMouse() {
    XCTAssertEqual(target(.main, focused: displayB, mouse: displayC), displayA)
  }

  func testChosenDisplayWins() {
    XCTAssertEqual(target(.display(displayB), focused: displayC, mouse: displayC), displayB)
  }

  func testMissingChosenDisplayFallsBackToMain() {
    XCTAssertEqual(
      target(.display(displayB), connected: [displayA, displayC], mouse: displayC), displayA)
  }

  func testNoMainFallsBackToMouseThenFirst() {
    XCTAssertEqual(
      PanelDisplay.target(
        choice: .main, connected: [displayB, displayC], main: nil, focused: nil, mouse: displayC),
      displayC)
    XCTAssertEqual(
      PanelDisplay.target(
        choice: .main, connected: [displayB, displayC], main: nil, focused: nil, mouse: nil),
      displayB)
  }

  func testNoDisplaysGivesNil() {
    XCTAssertNil(
      PanelDisplay.target(choice: .active, connected: [], main: nil, focused: nil, mouse: nil))
  }

  func testStoredRoundTrip() {
    for choice in [DisplayChoice.active, .main, .display(displayA)] {
      XCTAssertEqual(DisplayChoice(stored: choice.stored), choice)
    }
    XCTAssertEqual(DisplayChoice(stored: nil), .active)
    XCTAssertEqual(DisplayChoice(stored: "junk"), .active)
    XCTAssertEqual(DisplayChoice(stored: "display:"), .active)
  }

  func testMenuChecksCurrentChoice() {
    let infos = [
      DisplayInfo(id: displayA, name: "Built-in"), DisplayInfo(id: displayB, name: "Dell"),
    ]
    let entries = PanelDisplay.menuEntries(
      choice: .display(displayB), lastName: "Dell", displays: infos)
    XCTAssertEqual(
      entries.map(\.title), ["Active display", "Main display", "Built-in", "Dell"])
    XCTAssertEqual(entries.map(\.isChecked), [false, false, false, true])
  }

  func testMenuDefaultChecksActive() {
    let entries = PanelDisplay.menuEntries(choice: .active, lastName: nil, displays: [])
    XCTAssertEqual(entries.map(\.isChecked), [true, false])
  }

  func testMenuShowsMissingChosenDisplay() {
    let infos = [DisplayInfo(id: displayA, name: "Built-in")]
    let entries = PanelDisplay.menuEntries(
      choice: .display(displayB), lastName: "Dell", displays: infos)
    XCTAssertEqual(entries.last?.title, "Dell (not connected)")
    XCTAssertEqual(entries.last?.isChecked, true)
    XCTAssertEqual(entries.filter(\.isChecked).count, 1)
  }

  func testMenuMissingWithoutNameUsesPlaceholder() {
    let entries = PanelDisplay.menuEntries(choice: .display(displayB), lastName: nil, displays: [])
    XCTAssertEqual(entries.last?.title, "Unknown display (not connected)")
  }

  // MARK: per-setup memory

  func testSetupKeyIsSortedAndOrderIndependent() {
    XCTAssertEqual(DisplaySetup.key([displayC, displayA, displayB]), "A,B,C")
    XCTAssertNotEqual(
      DisplaySetup.key([displayA, displayA, displayB]), DisplaySetup.key([displayA, displayB]))
    XCTAssertEqual(DisplaySetup.key([displayA, displayB, displayA]), "A,A,B")
    XCTAssertEqual(DisplaySetup.key([]), "")
  }

  func testUnknownSetupIsActive() {
    XCTAssertEqual(DisplayChoiceMemory().choice(for: "A,B"), .active)
  }

  func testEachSetupKeepsItsOwnChoice() {
    var memory = DisplayChoiceMemory()
    memory.set(.display(displayB), name: "Office", for: "A,B")
    memory.set(.main, name: nil, for: "A")
    XCTAssertEqual(memory.choice(for: "A,B"), .display(displayB))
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
    memory.set(.display(displayA), name: "X", for: "keep")
    memory.set(.main, name: nil, for: "new")
    XCTAssertEqual(memory.choice(for: "keep"), .display(displayA))
  }

  func testForgetOthersKeepsOnlyCurrentSetup() {
    var memory = DisplayChoiceMemory()
    memory.set(.main, name: nil, for: "A")
    memory.set(.display(displayB), name: "B", for: "A,B")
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
    setting.set(.display(displayB), name: "Office", for: "A,B")
    setting.set(.main, name: nil, for: "A")
    let reloaded = PanelDisplaySetting(defaults: defaults)
    XCTAssertEqual(reloaded.choice(for: "A,B"), .display(displayB))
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
