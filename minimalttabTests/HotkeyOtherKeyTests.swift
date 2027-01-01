import XCTest

@testable import minimalttab

/// `Hotkey.decide` for keys other than Tab and Escape.
final class HotkeyOtherKeyTests: XCTestCase {
  private let fKey: Int64 = 3
  private let esc = Hotkey.escapeKeyCode

  func testOtherKeyDownWithPanelOpenIsSwallowed() {
    let decision = decide(.active(step: 1), .keyDown, [.option], key: fKey)
    XCTAssertEqual(
      decision,
      Hotkey.Decision(swallow: true, events: [], swallowedTabDown: false, swallowedKeys: [fKey]))
  }

  func testOtherKeyDownWithShiftAndPanelOpenIsSwallowed() {
    XCTAssertTrue(decide(.active(step: 1), .keyDown, [.option, .shift], key: fKey).swallow)
  }

  func testOtherKeyRepeatIsSwallowedWhenDownWasSwallowed() {
    let decision = decide(
      .active(step: 1), .keyDown, [.option], key: fKey, keys: [fKey], isRepeat: true)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [fKey])
  }

  func testOtherKeyRepeatIsSwallowedAfterOptionRelease() {
    let decision = decide(.active(step: 1), .keyDown, [], key: fKey, keys: [fKey], isRepeat: true)
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.events, [.optionReleased])
  }

  func testOtherKeyUpIsSwallowedAfterSwallowedDown() {
    let decision = decide(.active(step: 1), .keyUp, [.option], key: fKey, keys: [fKey])
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [])
  }

  func testOtherKeyUpIsSwallowedAfterPanelClosed() {
    let decision = decide(.idle, .keyUp, [], key: fKey, keys: [fKey])
    XCTAssertTrue(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [])
  }

  func testOtherKeyUpPassesWithoutSwallowedDown() {
    let decision = decide(.active(step: 1), .keyUp, [.option], key: fKey)
    XCTAssertFalse(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [])
  }

  func testOtherKeyUpOfAnotherKeyPassesAndKeepsSet() {
    let decision = decide(.active(step: 1), .keyUp, [.option], key: 14, keys: [fKey])
    XCTAssertFalse(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [fKey])
  }

  func testKeyHeldBeforePanelPassesRepeatAndKeyUp() {
    let repeatDown = decide(.active(step: 1), .keyDown, [.option], key: fKey, isRepeat: true)
    XCTAssertFalse(repeatDown.swallow)
    XCTAssertEqual(repeatDown.swallowedKeys, [])
    XCTAssertFalse(
      decide(.active(step: 1), .keyUp, [.option], key: fKey, keys: repeatDown.swallowedKeys).swallow
    )
  }

  func testOtherKeyPassesWhenPanelIsClosed() {
    let decision = decide(.idle, .keyDown, [.option], key: fKey)
    XCTAssertEqual(decision, Hotkey.Decision(swallow: false, events: [], swallowedTabDown: false))
    XCTAssertFalse(decide(.idle, .keyDown, [], key: fKey).swallow)
  }

  func testStaleSwallowedKeyDoesNotSwallowNewPressWhenPanelIsClosed() {
    let decision = decide(.idle, .keyDown, [], key: fKey, keys: [fKey])
    XCTAssertFalse(decision.swallow)
    XCTAssertEqual(decision.swallowedKeys, [])
  }

  func testOtherKeyWithCommandOrControlResetsAndPasses() {
    for modifier: KeyModifiers in [.command, .control] {
      let decision = decide(.active(step: 1), .keyDown, [.option, modifier], key: fKey)
      XCTAssertEqual(decision.events, [.reset])
      XCTAssertFalse(decision.swallow)
      XCTAssertEqual(decision.swallowedKeys, [])
    }
  }

  func testOtherKeyWithoutOptionCommitsAndPasses() {
    let decision = decide(.active(step: 1), .keyDown, [], key: fKey)
    XCTAssertEqual(decision.events, [.optionReleased])
    XCTAssertFalse(decision.swallow)
  }

  func testModifierOnlyEventsChangeNothingForOtherKeys() {
    let decision = decide(.active(step: 1), .flagsChanged, [.option], key: 58, keys: [fKey])
    XCTAssertEqual(
      decision,
      Hotkey.Decision(swallow: false, events: [], swallowedTabDown: false, swallowedKeys: [fKey]))
  }

  func testTabAndEscapeKeepTheSwallowedKeySet() {
    XCTAssertEqual(
      decide(.active(step: 1), .keyDown, [.option], keys: [fKey]).swallowedKeys, [fKey])
    XCTAssertEqual(
      decide(.active(step: 1), .keyDown, [.option], key: esc, keys: [fKey]).swallowedKeys, [fKey])
  }

  func testRepeatKeepsSwallowFlag() {
    let decision = decide(.active(step: 1), .keyDown, [.option], swallowed: true)
    XCTAssertTrue(decision.swallow)
    XCTAssertTrue(decision.swallowedTabDown)
    XCTAssertEqual(decision.events, [.tab(shift: false)])
  }

  func testRecoveryAfterTapDisabledUsesRealModifiers() {
    XCTAssertEqual(decide(.active(step: 3), .flagsChanged, []).events, [.optionReleased])
    XCTAssertEqual(decide(.active(step: 3), .flagsChanged, [.option]).events, [])
    XCTAssertEqual(
      decide(.active(step: 3), .flagsChanged, [.option, .command]).events, [.reset])
  }

  func testUnswallowedRepeatClearsFlagSoKeyUpPasses() {
    let repeatDown = decide(.active(step: 2), .keyDown, [.option, .command], swallowed: true)
    XCTAssertFalse(repeatDown.swallow)
    XCTAssertEqual(repeatDown.events, [.reset])
    XCTAssertFalse(repeatDown.swallowedTabDown)
    let release = decide(
      .idle, .keyUp, [.option, .command], swallowed: repeatDown.swallowedTabDown)
    XCTAssertFalse(release.swallow)
  }
}
