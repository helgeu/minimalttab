import XCTest

@testable import minimalttab

final class UnminimizeWaitTests: XCTestCase {
  func testNotMinimizedIsDone() {
    XCTAssertEqual(UnminimizeWait.decide(minimized: false, elapsedMilliseconds: 0), .done)
  }

  func testFailedReadEndsTheWait() {
    XCTAssertEqual(UnminimizeWait.decide(minimized: nil, elapsedMilliseconds: 10), .done)
  }

  func testMinimizedWaitsForTheRemainingTime() {
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 0), .wait(milliseconds: 500))
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 120), .wait(milliseconds: 380))
  }

  func testMinimizedAtTheBoundTimesOut() {
    XCTAssertEqual(UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 500), .timedOut)
    XCTAssertEqual(UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 900), .timedOut)
  }

  func testBoundMatchesTheOldPoll() {
    XCTAssertEqual(UnminimizeWait.timeoutMilliseconds, 25 * 20)
  }
}
