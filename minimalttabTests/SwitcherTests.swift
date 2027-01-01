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

  private let fKey: Int64 = 3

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
