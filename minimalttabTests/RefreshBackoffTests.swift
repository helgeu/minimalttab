import XCTest

@testable import minimalttab

final class RefreshBackoffTests: XCTestCase {
  func testDelayDoublesFromHalfSecond() {
    XCTAssertEqual(
      (1...5).map { RefreshBackoff.delayMilliseconds(afterFailures: $0) },
      [500, 1000, 2000, 4000, 8000])
  }

  func testDelayIsCapped() {
    XCTAssertEqual(RefreshBackoff.delayMilliseconds(afterFailures: 6), 10_000)
    XCTAssertEqual(RefreshBackoff.delayMilliseconds(afterFailures: 1000), 10_000)
  }

  func testZeroFailuresGivesFirstDelay() {
    XCTAssertEqual(RefreshBackoff.delayMilliseconds(afterFailures: 0), 500)
  }
}
