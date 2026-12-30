import XCTest

@testable import minimalttab

final class StartupOrderTests: XCTestCase {
  private func window(
    _ id: UInt64, number: UInt32?, minimized: Bool = false, hidden: Bool = false
  ) -> WindowInfo {
    WindowInfo(
      id: id, windowID: number, pid: 10, bundleID: nil, appName: "", title: "",
      isMinimized: minimized, isAppHidden: hidden, role: "AXWindow", subrole: "AXStandardWindow")
  }

  func testVisibleWindowsFollowTheFrontToBackOrder() {
    let windows = [window(1, number: 101), window(2, number: 102), window(3, number: 103)]
    let result = StartupOrder.seeded(
      MRUList(order: [1, 2, 3]), windows: windows, frontToBack: [103, 101, 102])
    XCTAssertEqual(result.order, [3, 1, 2])
  }

  func testMinimizedAndHiddenWindowsGoAfterVisibleOnesInTheirOrder() {
    let windows = [
      window(1, number: 101, minimized: true), window(2, number: 102),
      window(3, number: 103, hidden: true), window(4, number: 104),
    ]
    let result = StartupOrder.seeded(
      MRUList(order: [3, 1, 2, 4]), windows: windows, frontToBack: [104, 102])
    XCTAssertEqual(result.order, [4, 2, 3, 1])
  }

  func testMinimizedWindowInTheOrderListStaysBehindVisibleOnes() {
    let windows = [window(1, number: 101, minimized: true), window(2, number: 102)]
    let result = StartupOrder.seeded(
      MRUList(order: [1, 2]), windows: windows, frontToBack: [101, 102])
    XCTAssertEqual(result.order, [2, 1])
  }

  func testUnknownNumbersAreIgnored() {
    let windows = [window(1, number: 101), window(2, number: 102)]
    let result = StartupOrder.seeded(
      MRUList(order: [1, 2]), windows: windows, frontToBack: [999, 102, 888])
    XCTAssertEqual(result.order, [2, 1])
  }

  func testWindowsWithoutNumberKeepCacheOrder() {
    let windows = [window(1, number: nil), window(2, number: nil), window(3, number: nil)]
    let result = StartupOrder.seeded(
      MRUList(order: [2, 3, 1]), windows: windows, frontToBack: [101, 102])
    XCTAssertEqual(result.order, [2, 3, 1])
  }

  func testEmptyOrderKeepsCacheOrder() {
    let windows = [window(1, number: 101), window(2, number: 102)]
    let result = StartupOrder.seeded(MRUList(order: [2, 1]), windows: windows, frontToBack: [])
    XCTAssertEqual(result.order, [2, 1])
  }

  func testRepeatedNumbersCountOnce() {
    let windows = [window(1, number: 101), window(2, number: 102)]
    let result = StartupOrder.seeded(
      MRUList(order: [1, 2]), windows: windows, frontToBack: [102, 102, 101])
    XCTAssertEqual(result.order, [2, 1])
  }

  func testSeededChangeReordersTheCache() {
    let record = AppRecord(pid: 10, bundleID: nil, appName: "A", isHidden: false)
    var cache = apply(WindowCache(), .appLaunched(record))
    cache = apply(
      cache, .windowsReplaced(pid: 10, [window(1, number: 101), window(2, number: 102)]))
    cache = apply(cache, .seeded(frontToBack: [102, 101]))
    XCTAssertEqual(cache.mru.order, [2, 1])
  }

  func testWindowFocusedBeforeTheSeedStaysInFront() {
    let record = AppRecord(pid: 10, bundleID: nil, appName: "A", isHidden: false)
    var cache = apply(WindowCache(), .appLaunched(record))
    cache = apply(
      cache,
      .windowsReplaced(
        pid: 10, [window(1, number: 101), window(2, number: 102), window(3, number: 103)]))
    cache = apply(cache, .windowFocused(pid: 10, id: 3))
    cache = apply(cache, .seeded(frontToBack: [101, 102, 103]))
    XCTAssertEqual(cache.mru.order, [3, 1, 2])
  }

  func testFocusAfterTheSeedMovesToFrontAndDoesNotPin() {
    let record = AppRecord(pid: 10, bundleID: nil, appName: "A", isHidden: false)
    var cache = apply(WindowCache(), .appLaunched(record))
    cache = apply(
      cache, .windowsReplaced(pid: 10, [window(1, number: 101), window(2, number: 102)]))
    cache = apply(cache, .seeded(frontToBack: [101, 102]))
    cache = apply(cache, .windowFocused(pid: 10, id: 2))
    XCTAssertEqual(cache.mru.order, [2, 1])
    XCTAssertTrue(cache.focusedBeforeSeed.isEmpty)
  }

  func testPinnedWindowThatIsGoneIsDropped() {
    let result = StartupOrder.seeded(
      MRUList(order: [1, 2]), windows: [window(1, number: 101), window(2, number: 102)],
      frontToBack: [102, 101], focusedBefore: [9, 1])
    XCTAssertEqual(result.order, [1, 2])
  }
}
