import XCTest

@testable import minimalttab

final class WindowReadRetryTests: XCTestCase {
  func testBusyAppRoleReadRetries() {
    XCTAssertTrue(WindowReadRetry.shouldRetry(roleCodes: [0, -25204], round: 0))
    XCTAssertTrue(WindowReadRetry.shouldRetry(roleCodes: [-25200], round: 0))
  }

  func testCompleteReadDelivers() {
    XCTAssertFalse(WindowReadRetry.shouldRetry(roleCodes: [0, 0], round: 0))
    XCTAssertFalse(WindowReadRetry.shouldRetry(roleCodes: [], round: 0))
  }

  func testFinalErrorDoesNotRetry() {
    XCTAssertFalse(WindowReadRetry.shouldRetry(roleCodes: [-25205], round: 0))
  }

  func testRetriesAreBounded() {
    let round = WindowReadRetry.maxRounds
    XCTAssertFalse(WindowReadRetry.shouldRetry(roleCodes: [-25204], round: round))
  }

  func testNeverFocusedWindowsStayInTheCacheOrder() {
    var cache = WindowCache()
    cache.apps[1] = AppRecord(pid: 1, bundleID: nil, appName: "A", isHidden: false)
    let infos = (1...3).map {
      WindowInfo(
        id: UInt64($0), windowID: nil, pid: 1, bundleID: nil, appName: "", title: "W\($0)",
        isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
    }
    cache = apply(cache, .windowsReplaced(pid: 1, infos))
    XCTAssertEqual(cache.orderedWindows.map(\.title), ["W1", "W2", "W3"])
  }
}
