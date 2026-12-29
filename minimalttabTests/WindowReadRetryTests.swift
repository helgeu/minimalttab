import XCTest

@testable import minimalttab

final class WindowReadRetryTests: XCTestCase {
  private func read(_ id: UInt64, role: String?, code: Int32) -> WindowRoleRead {
    WindowRoleRead(
      info: WindowInfo(
        id: id, windowID: nil, pid: 1, bundleID: nil, appName: "", title: "W\(id)",
        isMinimized: false, isAppHidden: false, role: role, subrole: "AXStandardWindow"),
      roleCode: code)
  }

  func testGoodReadReplacesTheRole() {
    let result = WindowReadRetry.resolve(
      reads: [read(1, role: "AXWindow", code: 0)], lastKnown: [1: "AXOld"])
    XCTAssertEqual(result.windows.map(\.role), ["AXWindow"])
    XCTAssertEqual(result.roles, [1: "AXWindow"])
    XCTAssertFalse(result.needsRetry)
  }

  func testKnownWindowKeepsItsRoleWhenTheReadFails() {
    let result = WindowReadRetry.resolve(
      reads: [read(1, role: nil, code: -25204)], lastKnown: [1: "AXWindow"])
    XCTAssertEqual(result.windows.map(\.role), ["AXWindow"])
    XCTAssertEqual(result.roles, [1: "AXWindow"])
    XCTAssertEqual(result.failures, [RoleFailure(windowID: 1, code: -25204)])
    XCTAssertFalse(result.needsRetry)
  }

  func testNewWindowWithFailedReadIsHeldBack() {
    let result = WindowReadRetry.resolve(
      reads: [read(1, role: "AXWindow", code: 0), read(2, role: nil, code: -25204)],
      lastKnown: [:])
    XCTAssertEqual(result.windows.map(\.id), [1])
    XCTAssertEqual(result.heldBack, [2])
    XCTAssertNil(result.roles[2])
    XCTAssertTrue(result.needsRetry)
  }

  func testWindowThatLeftTheListIsRemoved() {
    let result = WindowReadRetry.resolve(
      reads: [read(1, role: "AXWindow", code: 0)], lastKnown: [1: "AXWindow", 2: "AXWindow"])
    XCTAssertEqual(result.roles, [1: "AXWindow"])
    XCTAssertEqual(result.windows.map(\.id), [1])
  }

  func testFinalErrorDeliversTheWindowAsRead() {
    let result = WindowReadRetry.resolve(
      reads: [read(1, role: nil, code: -25205)], lastKnown: [:])
    XCTAssertEqual(result.windows.map(\.id), [1])
    XCTAssertTrue(result.failures.isEmpty)
    XCTAssertFalse(result.needsRetry)
  }

  func testNeverFocusedWindowsStayInTheCacheOrder() {
    var cache = WindowCache()
    cache.apps[1] = AppRecord(pid: 1, bundleID: nil, appName: "A", isHidden: false)
    let infos = (1...3).map { read(UInt64($0), role: "AXWindow", code: 0).info }
    cache = apply(cache, .windowsReplaced(pid: 1, infos))
    XCTAssertEqual(cache.orderedWindows.map(\.title), ["W1", "W2", "W3"])
  }

  func testBoundedRoundsStopAtTheLimit() {
    var rounds = RetryRounds(limit: 2)
    XCTAssertEqual(rounds.next(), 1)
    XCTAssertEqual(rounds.next(), 2)
    XCTAssertNil(rounds.next())
  }

  func testRoundsStartAgainAfterAReset() {
    var rounds = RetryRounds(limit: 1)
    XCTAssertEqual(rounds.next(), 1)
    XCTAssertNil(rounds.next())
    rounds.reset()
    XCTAssertEqual(rounds.next(), 1)
  }

  func testRoundsWithoutLimitKeepGoing() {
    var rounds = RetryRounds(limit: nil)
    for expected in 1...50 { XCTAssertEqual(rounds.next(), expected) }
  }
}
