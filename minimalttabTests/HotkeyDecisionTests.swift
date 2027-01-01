import XCTest

@testable import minimalttab

/// Builds the input of `Hotkey.decide` with defaults for the keys that a test does not care about.
func decide(
  _ state: SwitcherState, _ kind: Hotkey.InputKind, _ modifiers: KeyModifiers,
  key keyCode: Int64 = Hotkey.tabKeyCode, swallowed: Bool = false,
  escSwallowed: Bool = false, escPassed: Bool = false, keys: Set<Int64> = [],
  isRepeat: Bool = false
) -> Hotkey.Decision {
  Hotkey.decide(
    state: state, swallowedTabDown: swallowed, swallowedEscDown: escSwallowed,
    passedEscDown: escPassed, swallowedKeys: keys,
    input: Hotkey.Input(
      kind: kind, keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat))
}

final class HotkeyDecisionTests: XCTestCase {
  func testOptionTabDownOpensAndIsSwallowed() {
    let decision = decide(.idle, .keyDown, [.option])
    XCTAssertEqual(
      decision, Hotkey.Decision(swallow: true, events: [.tab(shift: false)], swallowedTabDown: true)
    )
  }

  func testShiftTabDownIsBackwards() {
    XCTAssertEqual(decide(.idle, .keyDown, [.option, .shift]).events, [.tab(shift: true)])
  }

  func testTabUpSwallowedWhenDownWasSwallowedEvenIfOptionIsUp() {
    let decision = decide(.active(step: 1), .keyUp, [], swallowed: true)
    XCTAssertTrue(decision.swallow)
    XCTAssertFalse(decision.swallowedTabDown)
    XCTAssertEqual(decision.events, [.optionReleased])
  }

  func testTabUpPassesWhenDownWasNotSwallowed() {
    XCTAssertFalse(decide(.idle, .keyUp, [.option]).swallow)
    XCTAssertFalse(decide(.idle, .keyUp, []).swallow)
  }

  func testMissedOptionReleaseCommitsOnKeyDown() {
    let decision = decide(.active(step: 2), .keyDown, [], key: 14)
    XCTAssertEqual(decision.events, [.optionReleased])
    XCTAssertFalse(decision.swallow)
  }

  func testMissedOptionReleaseThenPlainTabIsNotSwallowed() {
    let decision = decide(.active(step: 2), .keyDown, [])
    XCTAssertEqual(decision.events, [.optionReleased])
    XCTAssertFalse(decision.swallow)
    XCTAssertFalse(decision.swallowedTabDown)
  }

  func testOptionReleaseOnFlagsChangedCommits() {
    XCTAssertEqual(decide(.active(step: 1), .flagsChanged, []).events, [.optionReleased])
    XCTAssertEqual(decide(.active(step: 1), .flagsChanged, [.option]).events, [])
    XCTAssertEqual(decide(.idle, .flagsChanged, [], key: 0).events, [])
  }

  func testCommandOrControlWhileActiveResets() {
    XCTAssertEqual(
      decide(.active(step: 1), .flagsChanged, [.option, .command]).events, [.reset])
    XCTAssertEqual(
      decide(.active(step: 1), .flagsChanged, [.option, .control]).events, [.reset])
    let decision = decide(.active(step: 1), .keyDown, [.option, .command])
    XCTAssertEqual(decision.events, [.reset])
    XCTAssertFalse(decision.swallow)
  }

  func testCommandWithoutOptionResetsNotCommits() {
    XCTAssertEqual(decide(.active(step: 1), .flagsChanged, [.command]).events, [.reset])
  }

  func testCommandWhileIdleDoesNothing() {
    XCTAssertEqual(decide(.idle, .flagsChanged, [.option, .command], key: 0).events, [])
    XCTAssertFalse(decide(.idle, .keyDown, [.option, .command]).swallow)
  }
}
