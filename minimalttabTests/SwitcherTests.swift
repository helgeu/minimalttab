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
}
