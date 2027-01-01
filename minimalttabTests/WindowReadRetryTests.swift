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
    XCTAssertEqual(rounds.upcoming, 1)
    rounds.consume()
    XCTAssertEqual(rounds.upcoming, 2)
    rounds.consume()
    XCTAssertNil(rounds.upcoming)
  }

  func testUpcomingDoesNotUseARound() {
    let rounds = RetryRounds(limit: 1)
    XCTAssertEqual(rounds.upcoming, 1)
    XCTAssertEqual(rounds.upcoming, 1)
  }

  func testRoundsStartAgainAfterAReset() {
    var rounds = RetryRounds(limit: 1)
    rounds.consume()
    XCTAssertNil(rounds.upcoming)
    rounds.reset()
    XCTAssertEqual(rounds.upcoming, 1)
  }

  func testRoundsWithoutLimitKeepGoing() {
    var rounds = RetryRounds(limit: nil)
    for expected in 1...50 {
      XCTAssertEqual(rounds.upcoming, expected)
      rounds.consume()
    }
  }
}

final class RefreshSlotTests: XCTestCase {
  func testEarlierRequestReplacesALaterPendingOne() {
    var slot = RefreshSlot()
    let late = slot.request(nowMilliseconds: 0, delayMilliseconds: 10_000)
    let early = slot.request(nowMilliseconds: 100, delayMilliseconds: 500)
    XCTAssertEqual(late, 1)
    XCTAssertEqual(early, 2)
    XCTAssertFalse(slot.fire(generation: 1))
    XCTAssertTrue(slot.fire(generation: 2))
  }

  func testLaterRequestWaitsForThePendingOne() {
    var slot = RefreshSlot()
    XCTAssertNotNil(slot.request(nowMilliseconds: 0, delayMilliseconds: 500))
    XCTAssertNil(slot.request(nowMilliseconds: 0, delayMilliseconds: 10_000))
    XCTAssertNil(slot.request(nowMilliseconds: 0, delayMilliseconds: 500))
  }

  func testSlotIsFreeAfterTheTimerFires() {
    var slot = RefreshSlot()
    let generation = slot.request(nowMilliseconds: 0, delayMilliseconds: 500) ?? -1
    XCTAssertTrue(slot.fire(generation: generation))
    XCTAssertFalse(slot.fire(generation: generation))
    XCTAssertNotNil(slot.request(nowMilliseconds: 600, delayMilliseconds: 500))
  }

  func testRefusedRequestsDoNotBurnTheSubscribeBudget() {
    var slot = RefreshSlot()
    var rounds = RetryRounds(limit: 2)
    for _ in 0..<20 {
      guard let round = rounds.upcoming else { break }
      let delay = RefreshBackoff.delayMilliseconds(afterFailures: round)
      if slot.request(nowMilliseconds: 0, delayMilliseconds: delay) != nil { rounds.consume() }
    }
    XCTAssertEqual(rounds.rounds, 1)
    XCTAssertEqual(rounds.upcoming, 2)
  }
}

final class RoleLogLimiterTests: XCTestCase {
  private let failure = RoleFailure(windowID: 1, code: -25204)

  func testFirstFailureLogsAtOnce() {
    var limiter = RoleLogLimiter()
    let lines = limiter.lines(for: [failure], nowSeconds: 0)
    XCTAssertEqual(lines.map(\.count), [1])
  }

  func testLaterFailuresLogOncePerMinuteWithACount() {
    var limiter = RoleLogLimiter()
    _ = limiter.lines(for: [failure], nowSeconds: 0)
    XCTAssertTrue(limiter.lines(for: [failure], nowSeconds: 10).isEmpty)
    XCTAssertTrue(limiter.lines(for: [failure], nowSeconds: 20).isEmpty)
    XCTAssertEqual(limiter.lines(for: [failure], nowSeconds: 60).map(\.count), [3])
    XCTAssertTrue(limiter.lines(for: [failure], nowSeconds: 70).isEmpty)
  }

  func testAHealedWindowLogsAtOnceNextTime() {
    var limiter = RoleLogLimiter()
    _ = limiter.lines(for: [failure], nowSeconds: 0)
    _ = limiter.lines(for: [], nowSeconds: 5)
    XCTAssertEqual(limiter.lines(for: [failure], nowSeconds: 6).map(\.count), [1])
  }

  func testTransientAttributeFailuresAreListedWithTheirCodes() {
    var read = attributeRead(title: "x", minimized: false, subrole: nil, codes: 0)
    read.titleCode = -25204
    read.subroleCode = -25204
    read.minimizedCode = -25205
    let result = WindowReadRetry.resolve(reads: [read], lastKnown: [:])
    XCTAssertEqual(
      result.attributeFailures,
      [
        AttributeFailure(windowID: 1, attribute: .title, code: -25204),
        AttributeFailure(windowID: 1, attribute: .subrole, code: -25204),
      ])
  }

  func testAttributeLogLimiterLimitsPerWindowAndAttribute() {
    var limiter = AttributeLogLimiter()
    let title = AttributeFailure(windowID: 1, attribute: .title, code: -25204)
    let subrole = AttributeFailure(windowID: 1, attribute: .subrole, code: -25204)
    XCTAssertEqual(limiter.lines(for: [title], nowSeconds: 0).map(\.count), [1])
    XCTAssertTrue(limiter.lines(for: [title], nowSeconds: 10).isEmpty)
    XCTAssertEqual(limiter.lines(for: [title, subrole], nowSeconds: 20).map(\.count), [1])
    XCTAssertEqual(limiter.lines(for: [title], nowSeconds: 60).map(\.count), [3])
  }

  private func attributeRead(
    title: String, minimized: Bool, subrole: String?, codes: Int32
  ) -> WindowRoleRead {
    WindowRoleRead(
      info: WindowInfo(
        id: 1, windowID: nil, pid: 1, bundleID: nil, appName: "", title: title,
        isMinimized: minimized, isAppHidden: false, role: "AXWindow", subrole: subrole),
      roleCode: 0, titleCode: codes, minimizedCode: codes, subroleCode: codes)
  }

  func testFailedReadsKeepTheLastGoodAttributes() {
    let kept = KeptAttributes(title: "Doc", isMinimized: true, subrole: "AXStandardWindow")
    let result = WindowReadRetry.resolve(
      reads: [attributeRead(title: "", minimized: false, subrole: nil, codes: -25204)],
      lastKnown: [:], lastAttributes: [1: kept])
    XCTAssertEqual(result.windows.first?.title, "Doc")
    XCTAssertEqual(result.windows.first?.isMinimized, true)
    XCTAssertEqual(result.windows.first?.subrole, "AXStandardWindow")
    XCTAssertEqual(result.attributes[1], kept)
  }

  func testGoodReadsReplaceTheKeptAttributes() {
    let kept = KeptAttributes(title: "Old", isMinimized: true, subrole: "AXDialog")
    let result = WindowReadRetry.resolve(
      reads: [attributeRead(title: "New", minimized: false, subrole: nil, codes: 0)],
      lastKnown: [:], lastAttributes: [1: kept])
    XCTAssertEqual(result.windows.first?.title, "New")
    XCTAssertEqual(result.windows.first?.isMinimized, false)
    XCTAssertNil(result.windows.first?.subrole)
    XCTAssertEqual(
      result.attributes[1], KeptAttributes(title: "New", isMinimized: false, subrole: nil))
  }

  func testNewWindowShowsTheReadValuesWhenReadsFail() {
    let result = WindowReadRetry.resolve(
      reads: [attributeRead(title: "", minimized: false, subrole: nil, codes: -25204)],
      lastKnown: [:])
    XCTAssertEqual(result.windows.first?.title, "")
    XCTAssertEqual(result.windows.first?.isMinimized, false)
  }

  func testFinalErrorDoesNotKeepOldAttributes() {
    let kept = KeptAttributes(title: "Old", isMinimized: true, subrole: "AXDialog")
    let result = WindowReadRetry.resolve(
      reads: [attributeRead(title: "", minimized: false, subrole: nil, codes: -25212)],
      lastKnown: [:], lastAttributes: [1: kept])
    XCTAssertEqual(result.windows.first?.title, "")
    XCTAssertEqual(result.windows.first?.isMinimized, false)
  }

  func testFailedAttributeReadAloneNeedsARetry() {
    let result = WindowReadRetry.resolve(
      reads: [attributeRead(title: "", minimized: false, subrole: nil, codes: -25204)],
      lastKnown: [1: "AXWindow"])
    XCTAssertTrue(result.heldBack.isEmpty)
    XCTAssertEqual(result.attributeFailed, [1])
    XCTAssertTrue(result.needsRetry)
  }

  func testGoodAndFinalAttributeReadsNeedNoRetry() {
    for code in [Int32(0), -25212] {
      let result = WindowReadRetry.resolve(
        reads: [attributeRead(title: "A", minimized: false, subrole: nil, codes: code)],
        lastKnown: [1: "AXWindow"])
      XCTAssertFalse(result.needsRetry)
    }
  }
}
