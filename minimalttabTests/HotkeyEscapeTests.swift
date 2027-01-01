import XCTest

@testable import minimalttab

/// `Hotkey.decide` for the Escape key.
final class HotkeyEscapeTests: XCTestCase {
  private let esc = Hotkey.escapeKeyCode

  func testEscapeWithPanelOpenCancelsAndIsSwallowed() {
    let decision = decide(.active(step: 2), .keyDown, [.option], key: esc)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.events, [.reset])
    XCTAssertTrue(decision.swallowedEscDown)
  }

  func testEscapeCancelKeepsShiftHeld() {
    XCTAssertEqual(
      decide(.active(step: 1), .keyDown, [.option, .shift], key: esc).events, [.reset])
  }

  func testCancelEmitsHideWithoutCommitAndReleaseAfterwardsDoesNothing() {
    let (idle, effects) = reduce(.active(step: 2), .reset)
    XCTAssertEqual(effects, [.hide])
    XCTAssertEqual(reduce(idle, .optionReleased).1, [])
  }

  func testEscapeRepeatAndKeyUpAreSwallowedAfterCancel() {
    let repeatDown = decide(.idle, .keyDown, [.option], key: esc, escSwallowed: true)
    XCTAssertTrue(repeatDown.swallow)
    XCTAssertEqual(repeatDown.events, [])
    XCTAssertTrue(repeatDown.swallowedEscDown)
    let release = decide(.idle, .keyUp, [], key: esc, escSwallowed: true)
    XCTAssertTrue(release.swallow)
    XCTAssertFalse(release.swallowedEscDown)
  }

  func testEscapePassesThroughWhenPanelIsClosed() {
    XCTAssertEqual(
      decide(.idle, .keyDown, [.option], key: esc),
      Hotkey.Decision(
        swallow: false, events: [], swallowedTabDown: false, passedEscDown: true))
    XCTAssertFalse(decide(.idle, .keyDown, [], key: esc).swallow)
    XCTAssertFalse(decide(.idle, .keyUp, [], key: esc).swallow)
  }

  func testEscapeWithoutOptionHeldCommitsAndPassesThrough() {
    let decision = decide(.active(step: 1), .keyDown, [], key: esc)
    XCTAssertEqual(decision.events, [.optionReleased])
    XCTAssertFalse(decision.swallow)
  }

  func testEscapeWithCommandOrControlStillResetsAndPassesThrough() {
    for modifier: KeyModifiers in [.command, .control] {
      let decision = decide(.active(step: 1), .keyDown, [.option, modifier], key: esc)
      XCTAssertEqual(decision.events, [.reset])
      XCTAssertFalse(decision.swallow)
    }
  }

  func testEscapeDownBeforePanelPassesAndMarksPressAsPassed() {
    let decision = decide(.idle, .keyDown, [], key: esc)
    XCTAssertFalse(decision.swallow)
    XCTAssertTrue(decision.passedEscDown)
  }

  func testHeldEscapeRepeatDoesNotCancelNewPanelAndPassesThrough() {
    let decision = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: true, isRepeat: true)
    XCTAssertFalse(decision.swallow)
    XCTAssertEqual(decision.events, [])
    XCTAssertFalse(decision.swallowedEscDown)
    XCTAssertTrue(decision.passedEscDown)
  }

  func testEscapeRepeatWithoutPassedMarkCancels() {
    let decision = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: false, isRepeat: true)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.events, [.reset])
    XCTAssertTrue(decision.swallowedEscDown)
  }

  func testNewEscapePressCancelsWhenPassedMarkIsStale() {
    let decision = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: true, isRepeat: false)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.events, [.reset])
    XCTAssertTrue(decision.swallowedEscDown)
    XCTAssertFalse(decision.passedEscDown)
  }

  func testHeldEscapeKeyUpPassesAndClearsMark() {
    let decision = decide(.active(step: 1), .keyUp, [.option], key: esc, escPassed: true)
    XCTAssertFalse(decision.swallow)
    XCTAssertFalse(decision.passedEscDown)
  }

  func testFreshEscapeAfterHeldPressEndsCancelsAgain() {
    let release = decide(.active(step: 1), .keyUp, [.option], key: esc, escPassed: true)
    let decision = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: release.passedEscDown)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.events, [.reset])
  }

  func testTabEventsKeepThePassedEscapeMark() {
    let decision = decide(.active(step: 1), .keyDown, [.option], escPassed: true)
    XCTAssertTrue(decision.passedEscDown)
  }

  func testEscapeDuringSwitchInProgressCancelsAndTabRestartsAtStepOne() {
    let cancel = decide(.active(step: 3), .keyDown, [.option], key: esc)
    XCTAssertEqual(cancel.events, [.reset])
    let restart = decide(.idle, .keyDown, [.option], swallowed: false)
    XCTAssertEqual(restart.events, [.tab(shift: false)])
    XCTAssertEqual(reduce(.idle, .tab(shift: false)).1, [.show(step: 1)])
  }
}
