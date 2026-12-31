import XCTest

@testable import minimalttab

final class SeedDeadlineTests: XCTestCase {
  func testTimerOfCurrentRunIsCurrent() {
    var deadline = SeedDeadline()
    let run = deadline.begin()
    XCTAssertTrue(deadline.isCurrent(run))
  }

  func testInvalidateMakesTimerStale() {
    var deadline = SeedDeadline()
    let run = deadline.begin()
    deadline.invalidate()
    XCTAssertFalse(deadline.isCurrent(run))
  }

  func testTimerOfEarlierRunIsStaleAfterRestart() {
    var deadline = SeedDeadline()
    let first = deadline.begin()
    deadline.invalidate()
    let second = deadline.begin()
    XCTAssertFalse(deadline.isCurrent(first))
    XCTAssertTrue(deadline.isCurrent(second))
  }

  func testResultStampedAfterStopAndStartIsCurrentButOldStampIsNot() {
    var deadline = SeedDeadline()
    _ = deadline.begin()
    let oldWorkerStamp = deadline.generation
    deadline.invalidate()
    _ = deadline.begin()
    let newWorkerStamp = deadline.generation
    XCTAssertFalse(deadline.isCurrent(oldWorkerStamp))
    XCTAssertTrue(deadline.isCurrent(newWorkerStamp))
  }
}
