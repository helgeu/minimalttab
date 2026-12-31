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

  func testWithoutSubscriptionWaitsInSlices() {
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 0, subscribed: false),
      .wait(milliseconds: 50))
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 470, subscribed: false),
      .wait(milliseconds: 30))
  }

  func testWithoutSubscriptionKeepsTheBound() {
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: true, elapsedMilliseconds: 500, subscribed: false),
      .timedOut)
    XCTAssertEqual(
      UnminimizeWait.decide(minimized: false, elapsedMilliseconds: 20, subscribed: false), .done)
  }

  func testDrainTakesAllStaleSignals() {
    var left = 3
    let taken = UnminimizeWait.drain {
      guard left > 0 else { return false }
      left -= 1
      return true
    }
    XCTAssertEqual(taken, 3)
    XCTAssertEqual(left, 0)
  }

  func testDrainWithNoSignalTakesNone() {
    XCTAssertEqual(UnminimizeWait.drain { false }, 0)
  }

  func testRunDrainsThenUnminimizesThenWaits() {
    var log: [String] = []
    UnminimizeWait.run(
      drain: { log.append("drain") },
      unminimize: { log.append("unminimize") },
      wait: { log.append("wait") })
    XCTAssertEqual(log, ["drain", "unminimize", "wait"])
  }
}
