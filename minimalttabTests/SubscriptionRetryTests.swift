import XCTest

@testable import minimalttab

final class SubscriptionRetryTests: XCTestCase {
  func testSuccessClearsTheName() {
    var retry = SubscriptionRetry(pending: ["A", "B"])
    retry.record("A", code: 0)
    XCTAssertEqual(retry.pending, ["B"])
  }

  func testAlreadyRegisteredClearsTheName() {
    var retry = SubscriptionRetry(pending: ["A"])
    retry.record("A", code: -25209)
    XCTAssertTrue(retry.isComplete)
  }

  func testCannotCompleteStaysPending() {
    var retry = SubscriptionRetry(pending: ["A"])
    retry.record("A", code: -25204)
    XCTAssertEqual(retry.pending, ["A"])
    XCTAssertFalse(retry.isComplete)
  }

  func testNotImplementedIsFinal() {
    var retry = SubscriptionRetry(pending: ["A"])
    retry.record("A", code: -25207)
    XCTAssertTrue(retry.isComplete)
  }

  func testHealsOnLaterRound() {
    var retry = SubscriptionRetry(pending: ["A", "B"])
    retry.record("A", code: -25204)
    retry.record("B", code: 0)
    retry.record("A", code: 0)
    XCTAssertTrue(retry.isComplete)
  }
}
