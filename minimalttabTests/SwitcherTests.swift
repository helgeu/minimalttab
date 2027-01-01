import XCTest

@testable import minimalttab

final class SwitcherTests: XCTestCase {
  func testTabWhileIdleOpens() {
    let (state, effects) = reduce(.idle, .tab(shift: false))
    XCTAssertEqual(state, .active(step: 1))
    XCTAssertEqual(effects, [.show(step: 1)])
  }

  func testShiftTabWhileIdleOpensBackwards() {
    let (state, effects) = reduce(.idle, .tab(shift: true))
    XCTAssertEqual(state, .active(step: -1))
    XCTAssertEqual(effects, [.show(step: -1)])
  }

  func testRepeatedTabAdvances() {
    let (state, effects) = reduce(.active(step: 1), .tab(shift: false))
    XCTAssertEqual(state, .active(step: 2))
    XCTAssertEqual(effects, [.select(step: 2)])
  }

  func testShiftTabGoesBack() {
    let (state, effects) = reduce(.active(step: 3), .tab(shift: true))
    XCTAssertEqual(state, .active(step: 2))
    XCTAssertEqual(effects, [.select(step: 2)])
  }

  func testOptionReleaseCommitsAndGoesIdle() {
    let (state, effects) = reduce(.active(step: 2), .optionReleased)
    XCTAssertEqual(state, .idle)
    XCTAssertEqual(effects, [.commit(step: 2), .hide])
  }

  func testOptionReleaseWhileIdleDoesNothing() {
    let (state, effects) = reduce(.idle, .optionReleased)
    XCTAssertEqual(state, .idle)
    XCTAssertEqual(effects, [])
  }

  func testResetWhileActiveHidesWithoutCommit() {
    let (state, effects) = reduce(.active(step: 4), .reset)
    XCTAssertEqual(state, .idle)
    XCTAssertEqual(effects, [.hide])
  }

  func testResetWhileIdleDoesNothing() {
    let (state, effects) = reduce(.idle, .reset)
    XCTAssertEqual(state, .idle)
    XCTAssertEqual(effects, [])
  }

  func testEventsAfterCommitStartNewSession() {
    let (idle, _) = reduce(.active(step: 2), .optionReleased)
    XCTAssertEqual(reduce(idle, .optionReleased).1, [])
    let (state, effects) = reduce(idle, .tab(shift: false))
    XCTAssertEqual(state, .active(step: 1))
    XCTAssertEqual(effects, [.show(step: 1)])
  }

  func testFullSequence() {
    let events: [SwitcherEvent] = [
      .tab(shift: false), .tab(shift: false), .tab(shift: false), .tab(shift: true),
      .optionReleased,
    ]
    let result = events.reduce((SwitcherState.idle, [SwitcherEffect]())) { acc, event in
      let (state, effects) = reduce(acc.0, event)
      return (state, acc.1 + effects)
    }
    XCTAssertEqual(result.0, .idle)
    XCTAssertEqual(
      result.1,
      [
        .show(step: 1), .select(step: 2), .select(step: 3), .select(step: 2),
        .commit(step: 2), .hide,
      ])
  }

  func testShouldSwallow() {
    let tab = Hotkey.tabKeyCode
    XCTAssertTrue(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.option]))
    XCTAssertTrue(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.option, .shift]))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: tab, modifiers: []))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.shift]))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.option, .command]))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.option, .control]))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: tab, modifiers: [.command]))
    XCTAssertFalse(Hotkey.shouldSwallow(keyCode: 14, modifiers: [.option]))
  }

  func testIsOptionRelease() {
    XCTAssertTrue(Hotkey.isOptionRelease(modifiers: [], state: .active(step: 1)))
    XCTAssertTrue(Hotkey.isOptionRelease(modifiers: [.shift], state: .active(step: 1)))
    XCTAssertFalse(Hotkey.isOptionRelease(modifiers: [.option], state: .active(step: 1)))
    XCTAssertFalse(Hotkey.isOptionRelease(modifiers: [], state: .idle))
  }

  func testIndexWrapsAround() {
    XCTAssertEqual(Hotkey.index(forStep: 1, count: 3), 1)
    XCTAssertEqual(Hotkey.index(forStep: 3, count: 3), 0)
    XCTAssertEqual(Hotkey.index(forStep: 4, count: 3), 1)
    XCTAssertEqual(Hotkey.index(forStep: -1, count: 3), 2)
    XCTAssertEqual(Hotkey.index(forStep: -4, count: 3), 2)
    XCTAssertNil(Hotkey.index(forStep: 1, count: 0))
  }

  private func decide(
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

  func testOptionTabDownOpensAndIsSwallowed() {
    let d = decide(.idle, .keyDown, [.option])
    XCTAssertEqual(
      d, Hotkey.Decision(swallow: true, events: [.tab(shift: false)], swallowedTabDown: true))
  }

  func testShiftTabDownIsBackwards() {
    XCTAssertEqual(decide(.idle, .keyDown, [.option, .shift]).events, [.tab(shift: true)])
  }

  func testTabUpSwallowedWhenDownWasSwallowedEvenIfOptionIsUp() {
    let d = decide(.active(step: 1), .keyUp, [], swallowed: true)
    XCTAssertTrue(d.swallow)
    XCTAssertFalse(d.swallowedTabDown)
    XCTAssertEqual(d.events, [.optionReleased])
  }

  func testTabUpPassesWhenDownWasNotSwallowed() {
    XCTAssertFalse(decide(.idle, .keyUp, [.option]).swallow)
    XCTAssertFalse(decide(.idle, .keyUp, []).swallow)
  }

  func testMissedOptionReleaseCommitsOnKeyDown() {
    let d = decide(.active(step: 2), .keyDown, [], key: 14)
    XCTAssertEqual(d.events, [.optionReleased])
    XCTAssertFalse(d.swallow)
  }

  func testMissedOptionReleaseThenPlainTabIsNotSwallowed() {
    let d = decide(.active(step: 2), .keyDown, [])
    XCTAssertEqual(d.events, [.optionReleased])
    XCTAssertFalse(d.swallow)
    XCTAssertFalse(d.swallowedTabDown)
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
    let d = decide(.active(step: 1), .keyDown, [.option, .command])
    XCTAssertEqual(d.events, [.reset])
    XCTAssertFalse(d.swallow)
  }

  func testCommandWithoutOptionResetsNotCommits() {
    XCTAssertEqual(decide(.active(step: 1), .flagsChanged, [.command]).events, [.reset])
  }

  func testCommandWhileIdleDoesNothing() {
    XCTAssertEqual(decide(.idle, .flagsChanged, [.option, .command], key: 0).events, [])
    XCTAssertFalse(decide(.idle, .keyDown, [.option, .command]).swallow)
  }

  private let fKey: Int64 = 3

  func testOtherKeyDownWithPanelOpenIsSwallowed() {
    let d = decide(.active(step: 1), .keyDown, [.option], key: fKey)
    XCTAssertEqual(
      d, Hotkey.Decision(swallow: true, events: [], swallowedTabDown: false, swallowedKeys: [fKey]))
  }

  func testOtherKeyDownWithShiftAndPanelOpenIsSwallowed() {
    XCTAssertTrue(decide(.active(step: 1), .keyDown, [.option, .shift], key: fKey).swallow)
  }

  func testOtherKeyRepeatIsSwallowedWhenDownWasSwallowed() {
    let d = decide(.active(step: 1), .keyDown, [.option], key: fKey, keys: [fKey], isRepeat: true)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [fKey])
  }

  func testOtherKeyRepeatIsSwallowedAfterOptionRelease() {
    let d = decide(.active(step: 1), .keyDown, [], key: fKey, keys: [fKey], isRepeat: true)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.events, [.optionReleased])
  }

  func testOtherKeyUpIsSwallowedAfterSwallowedDown() {
    let d = decide(.active(step: 1), .keyUp, [.option], key: fKey, keys: [fKey])
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [])
  }

  func testOtherKeyUpIsSwallowedAfterPanelClosed() {
    let d = decide(.idle, .keyUp, [], key: fKey, keys: [fKey])
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [])
  }

  func testOtherKeyUpPassesWithoutSwallowedDown() {
    let d = decide(.active(step: 1), .keyUp, [.option], key: fKey)
    XCTAssertFalse(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [])
  }

  func testOtherKeyUpOfAnotherKeyPassesAndKeepsSet() {
    let d = decide(.active(step: 1), .keyUp, [.option], key: 14, keys: [fKey])
    XCTAssertFalse(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [fKey])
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
    let d = decide(.idle, .keyDown, [.option], key: fKey)
    XCTAssertEqual(d, Hotkey.Decision(swallow: false, events: [], swallowedTabDown: false))
    XCTAssertFalse(decide(.idle, .keyDown, [], key: fKey).swallow)
  }

  func testStaleSwallowedKeyDoesNotSwallowNewPressWhenPanelIsClosed() {
    let d = decide(.idle, .keyDown, [], key: fKey, keys: [fKey])
    XCTAssertFalse(d.swallow)
    XCTAssertEqual(d.swallowedKeys, [])
  }

  func testOtherKeyWithCommandOrControlResetsAndPasses() {
    for modifier: KeyModifiers in [.command, .control] {
      let d = decide(.active(step: 1), .keyDown, [.option, modifier], key: fKey)
      XCTAssertEqual(d.events, [.reset])
      XCTAssertFalse(d.swallow)
      XCTAssertEqual(d.swallowedKeys, [])
    }
  }

  func testOtherKeyWithoutOptionCommitsAndPasses() {
    let d = decide(.active(step: 1), .keyDown, [], key: fKey)
    XCTAssertEqual(d.events, [.optionReleased])
    XCTAssertFalse(d.swallow)
  }

  func testModifierOnlyEventsChangeNothingForOtherKeys() {
    let d = decide(.active(step: 1), .flagsChanged, [.option], key: 58, keys: [fKey])
    XCTAssertEqual(
      d,
      Hotkey.Decision(swallow: false, events: [], swallowedTabDown: false, swallowedKeys: [fKey]))
  }

  func testTabAndEscapeKeepTheSwallowedKeySet() {
    XCTAssertEqual(
      decide(.active(step: 1), .keyDown, [.option], keys: [fKey]).swallowedKeys, [fKey])
    XCTAssertEqual(
      decide(.active(step: 1), .keyDown, [.option], key: esc, keys: [fKey]).swallowedKeys, [fKey])
  }

  func testRepeatKeepsSwallowFlag() {
    let d = decide(.active(step: 1), .keyDown, [.option], swallowed: true)
    XCTAssertTrue(d.swallow)
    XCTAssertTrue(d.swallowedTabDown)
    XCTAssertEqual(d.events, [.tab(shift: false)])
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
    let up = decide(.idle, .keyUp, [.option, .command], swallowed: repeatDown.swallowedTabDown)
    XCTAssertFalse(up.swallow)
  }

  private let esc = Hotkey.escapeKeyCode

  func testEscapeWithPanelOpenCancelsAndIsSwallowed() {
    let d = decide(.active(step: 2), .keyDown, [.option], key: esc)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.events, [.reset])
    XCTAssertTrue(d.swallowedEscDown)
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
    let up = decide(.idle, .keyUp, [], key: esc, escSwallowed: true)
    XCTAssertTrue(up.swallow)
    XCTAssertFalse(up.swallowedEscDown)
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
    let d = decide(.active(step: 1), .keyDown, [], key: esc)
    XCTAssertEqual(d.events, [.optionReleased])
    XCTAssertFalse(d.swallow)
  }

  func testEscapeWithCommandOrControlStillResetsAndPassesThrough() {
    for modifier: KeyModifiers in [.command, .control] {
      let d = decide(.active(step: 1), .keyDown, [.option, modifier], key: esc)
      XCTAssertEqual(d.events, [.reset])
      XCTAssertFalse(d.swallow)
    }
  }

  func testEscapeDownBeforePanelPassesAndMarksPressAsPassed() {
    let d = decide(.idle, .keyDown, [], key: esc)
    XCTAssertFalse(d.swallow)
    XCTAssertTrue(d.passedEscDown)
  }

  func testHeldEscapeRepeatDoesNotCancelNewPanelAndPassesThrough() {
    let d = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: true, isRepeat: true)
    XCTAssertFalse(d.swallow)
    XCTAssertEqual(d.events, [])
    XCTAssertFalse(d.swallowedEscDown)
    XCTAssertTrue(d.passedEscDown)
  }

  func testEscapeRepeatWithoutPassedMarkCancels() {
    let d = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: false, isRepeat: true)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.events, [.reset])
    XCTAssertTrue(d.swallowedEscDown)
  }

  func testNewEscapePressCancelsWhenPassedMarkIsStale() {
    let d = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: true, isRepeat: false)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.events, [.reset])
    XCTAssertTrue(d.swallowedEscDown)
    XCTAssertFalse(d.passedEscDown)
  }

  func testHeldEscapeKeyUpPassesAndClearsMark() {
    let d = decide(.active(step: 1), .keyUp, [.option], key: esc, escPassed: true)
    XCTAssertFalse(d.swallow)
    XCTAssertFalse(d.passedEscDown)
  }

  func testFreshEscapeAfterHeldPressEndsCancelsAgain() {
    let up = decide(.active(step: 1), .keyUp, [.option], key: esc, escPassed: true)
    let d = decide(
      .active(step: 1), .keyDown, [.option], key: esc, escPassed: up.passedEscDown)
    XCTAssertTrue(d.swallow)
    XCTAssertEqual(d.events, [.reset])
  }

  func testTabEventsKeepThePassedEscapeMark() {
    let d = decide(.active(step: 1), .keyDown, [.option], escPassed: true)
    XCTAssertTrue(d.passedEscDown)
  }

  func testEscapeDuringSwitchInProgressCancelsAndTabRestartsAtStepOne() {
    let cancel = decide(.active(step: 3), .keyDown, [.option], key: esc)
    XCTAssertEqual(cancel.events, [.reset])
    let restart = decide(.idle, .keyDown, [.option], swallowed: false)
    XCTAssertEqual(restart.events, [.tab(shift: false)])
    XCTAssertEqual(reduce(.idle, .tab(shift: false)).1, [.show(step: 1)])
  }
}
