import XCTest

@testable import minimalttab

final class AXReadLedgerTests: XCTestCase {
  func testNoAppsHasNoProblems() {
    XCTAssertTrue(AXReadLedger().problems.isEmpty)
    XCTAssertEqual(AXReadLedger().report, "")
  }

  func testAppWithoutFinishedReadIsAProblem() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 5, name: "Mail")
    XCTAssertEqual(ledger.problems, [.init(pid: 5, appName: "Mail", state: .pending)])
    XCTAssertEqual(ledger.report, "ax read failed: Mail (pid 5): no read finished\n")
  }

  func testFailedReadIsReportedWithCode() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 5, name: "Mail")
    ledger.readFailed(pid: 5, code: -25204, attempt: 2)
    XCTAssertEqual(ledger.report, "ax read failed: Mail (pid 5): AXError -25204, attempt 2\n")
  }

  func testSuccessAfterFailureClearsTheProblem() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 5, name: "Mail")
    ledger.readFailed(pid: 5, code: -25204, attempt: 1)
    ledger.readSucceeded(pid: 5)
    XCTAssertTrue(ledger.problems.isEmpty)
  }

  func testFailureAfterSuccessIsAProblem() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 5, name: "Mail")
    ledger.readSucceeded(pid: 5)
    ledger.readFailed(pid: 5, code: -25204, attempt: 1)
    XCTAssertEqual(ledger.problems.count, 1)
  }

  func testTerminatedAppIsForgottenAndLateSignalsIgnored() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 5, name: "Mail")
    ledger.terminated(pid: 5)
    ledger.readFailed(pid: 5, code: 1, attempt: 1)
    XCTAssertTrue(ledger.problems.isEmpty)
  }

  func testProblemsSortedByPid() {
    var ledger = AXReadLedger()
    ledger.launched(pid: 9, name: "B")
    ledger.launched(pid: 3, name: "A")
    XCTAssertEqual(ledger.problems.map(\.pid), [3, 9])
  }

  private func mixedLedger() -> AXReadLedger {
    var ledger = AXReadLedger()
    ledger.launched(pid: 1, name: "Fixture")
    ledger.readSucceeded(pid: 1)
    ledger.launched(pid: 7, name: "Slack")
    ledger.readFailed(pid: 7, code: -25204, attempt: 3)
    return ledger
  }

  func testNoRequiredPidsMeansEveryAppBlocks() {
    let decision = mixedLedger().decide(required: nil)
    XCTAssertEqual(decision.blocking.map(\.pid), [7])
    XCTAssertTrue(decision.ignored.isEmpty)
  }

  func testFailureOfUnrequiredAppIsOnlyANote() {
    let decision = mixedLedger().decide(required: [1])
    XCTAssertTrue(decision.blocking.isEmpty)
    XCTAssertEqual(decision.ignored.map(\.pid), [7])
    XCTAssertEqual(
      decision.report,
      "note: ignored ax read failure: Slack (pid 7): AXError -25204, attempt 3\n")
  }

  func testFailureOfRequiredAppBlocks() {
    let decision = mixedLedger().decide(required: [1, 7])
    XCTAssertEqual(decision.blocking.map(\.pid), [7])
    XCTAssertTrue(decision.ignored.isEmpty)
    XCTAssertTrue(decision.report.hasPrefix("ax read failed: Slack"))
  }

  func testRequiredPidThatIsNotRunningBlocks() {
    let decision = mixedLedger().decide(required: [1, 99])
    XCTAssertEqual(decision.blocking.map(\.pid), [99])
    XCTAssertTrue(decision.report.contains("required pid 99 is not running"))
  }
}
