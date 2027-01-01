import XCTest

@testable import minimalttab

final class ReadRetryBudgetTests: XCTestCase {
  private func resolution(heldBack: [UInt64] = [], attributeFailed: [UInt64] = [])
    -> RoleResolution
  {
    var result = RoleResolution(windows: [], heldBack: heldBack, roles: [:], failures: [])
    result.attributeFailed = attributeFailed
    return result
  }

  /// One read as the worker does it. Returns the round that the retry used, or nil.
  @discardableResult
  private func read(_ budget: inout ReadRetryBudget, _ resolution: RoleResolution) -> Int? {
    budget.observe(resolution)
    guard let round = budget.upcoming(for: resolution) else { return nil }
    budget.consume(for: resolution)
    return round
  }

  func testAttributeOnlyFailureStopsAfterTheLimit() {
    var budget = ReadRetryBudget()
    let failing = resolution(attributeFailed: [1])
    let rounds = (0..<30).compactMap { _ in read(&budget, failing) }
    XCTAssertEqual(rounds, Array(1...ReadRetryBudget.maxAttributeRounds))
  }

  func testAttributeLimitCoversAboutOneMinuteOfBackoff() {
    let total = (1...ReadRetryBudget.maxAttributeRounds).reduce(0) {
      $0 + RefreshBackoff.delayMilliseconds(afterFailures: $1)
    }
    XCTAssertEqual(total, 45_500)
  }

  func testHeldBackWindowRetriesWithoutLimit() {
    var budget = ReadRetryBudget()
    let waiting = resolution(heldBack: [1])
    let rounds = (0..<50).compactMap { _ in read(&budget, waiting) }
    XCTAssertEqual(rounds, Array(1...50))
  }

  func testCleanReadGivesAFreshAttributeBudget() {
    var budget = ReadRetryBudget()
    let failing = resolution(attributeFailed: [1])
    for _ in 0..<20 { read(&budget, failing) }
    XCTAssertNil(budget.upcoming(for: failing))
    XCTAssertNil(read(&budget, resolution()))
    XCTAssertEqual(read(&budget, failing), 1)
  }

  func testSameWindowStillFailingStaysOutOfBudget() {
    var budget = ReadRetryBudget()
    for _ in 0..<20 { read(&budget, resolution(attributeFailed: [1])) }
    XCTAssertNil(read(&budget, resolution(attributeFailed: [1])))
  }

  func testANewFailingWindowGivesAFreshAttributeBudget() {
    var budget = ReadRetryBudget()
    for _ in 0..<20 { read(&budget, resolution(attributeFailed: [1])) }
    XCTAssertEqual(read(&budget, resolution(attributeFailed: [1, 2])), 1)
  }

  func testAWindowThatStopsFailingDoesNotResetTheBudget() {
    var budget = ReadRetryBudget()
    for _ in 0..<20 { read(&budget, resolution(attributeFailed: [1, 2])) }
    XCTAssertNil(read(&budget, resolution(attributeFailed: [1])))
  }

  func testNoFailureNeedsNoRetry() {
    let budget = ReadRetryBudget()
    XCTAssertNil(budget.upcoming(for: resolution()))
  }

  func testHeldBackWindowUsesTheRoleBudgetAndNotTheAttributeBudget() {
    var budget = ReadRetryBudget()
    let both = resolution(heldBack: [1], attributeFailed: [2])
    for _ in 0..<20 { read(&budget, both) }
    XCTAssertEqual(budget.role.rounds, 20)
    XCTAssertEqual(budget.attribute.rounds, 0)
  }

  func testHeldBackWindowStillRetriesWhenTheAttributeBudgetIsUsed() {
    var budget = ReadRetryBudget()
    for _ in 0..<20 { read(&budget, resolution(attributeFailed: [2])) }
    XCTAssertEqual(read(&budget, resolution(heldBack: [1], attributeFailed: [2])), 1)
  }

  func testRoleBudgetStartsAgainWhenNoWindowIsHeldBack() {
    var budget = ReadRetryBudget()
    for _ in 0..<5 { read(&budget, resolution(heldBack: [1])) }
    read(&budget, resolution(attributeFailed: [2]))
    XCTAssertEqual(budget.role.rounds, 0)
  }
}
