import XCTest

@testable import minimalttab

final class HiddenFocusPlanTests: XCTestCase {
  func testFirstActionPollsTheWindowListSoon() {
    XCTAssertEqual(HiddenFocusPlan().first, .pollWindow(afterMilliseconds: 15))
  }

  func testStageTwoRunsAtOnceWhenTheWindowIsOnScreen() {
    var plan = HiddenFocusPlan()
    XCTAssertEqual(
      plan.windowPolled(onScreen: true), .runStageTwo(attempt: 1, afterMilliseconds: 0))
    XCTAssertEqual(plan.stageTwoRan(), .verify(afterMilliseconds: 150))
    XCTAssertEqual(plan.verified(true), .finish(.focused(attempts: 1)))
  }

  func testPollingContinuesUntilTheShowLimitThenRunsStageTwoAnyway() {
    var plan = HiddenFocusPlan()
    var polls = 0
    var action = plan.windowPolled(onScreen: false)
    while action == .pollWindow(afterMilliseconds: 15), polls < 100 {
      polls += 1
      action = plan.windowPolled(onScreen: false)
    }
    XCTAssertEqual(action, .runStageTwo(attempt: 1, afterMilliseconds: 0))
    XCTAssertEqual(polls + 1, 27)
    XCTAssertLessThan((polls + 1) * 15, 420)
  }

  func testAWindowThatShowsLateStillRunsStageTwoBeforeTheLimit() {
    var plan = HiddenFocusPlan()
    for _ in 0..<5 {
      XCTAssertEqual(plan.windowPolled(onScreen: false), .pollWindow(afterMilliseconds: 15))
    }
    XCTAssertEqual(
      plan.windowPolled(onScreen: true), .runStageTwo(attempt: 1, afterMilliseconds: 0))
  }

  func testAFailedCheckRunsStageTwoAgainAndSucceedsOnTheSecondAttempt() {
    var plan = HiddenFocusPlan()
    _ = plan.windowPolled(onScreen: true)
    _ = plan.stageTwoRan()
    XCTAssertEqual(plan.verified(false), .runStageTwo(attempt: 2, afterMilliseconds: 150))
    XCTAssertEqual(plan.stageTwoRan(), .verify(afterMilliseconds: 150))
    XCTAssertEqual(plan.verified(true), .finish(.focused(attempts: 2)))
  }

  func testStageTwoRunsThreeTimesAtTheMostThenGivesUp() {
    var plan = HiddenFocusPlan()
    _ = plan.windowPolled(onScreen: true)
    _ = plan.stageTwoRan()
    XCTAssertEqual(plan.verified(false), .runStageTwo(attempt: 2, afterMilliseconds: 150))
    _ = plan.stageTwoRan()
    XCTAssertEqual(plan.verified(false), .runStageTwo(attempt: 3, afterMilliseconds: 150))
    _ = plan.stageTwoRan()
    XCTAssertEqual(plan.verified(false), .finish(.gaveUp(attempts: 3)))
  }

  func testStageTwoRunsThreeHundredMillisecondsApart() {
    XCTAssertEqual(
      HiddenFocusPlan.verifyDelayMilliseconds + HiddenFocusPlan.retryGapMilliseconds, 300)
  }

  func testAnAnswerOutOfOrderEndsThePlanInsteadOfRunningSteps() {
    var plan = HiddenFocusPlan()
    XCTAssertEqual(plan.verified(true), .finish(.gaveUp(attempts: 0)))
    XCTAssertEqual(plan.stageTwoRan(), .finish(.gaveUp(attempts: 0)))
  }
}
