import XCTest

@testable import minimalttab

@MainActor
final class WindowCacheStoreTests: XCTestCase {
  private var seededCount = 0

  private func makeStore(frontmostPid: Int32? = nil) -> WindowCacheStore {
    var observer = WindowCacheObserver.silent
    observer.seeded = { [weak self] _, _ in
      MainActor.assumeIsolated { self?.seededCount += 1 }
    }
    return WindowCacheStore(observer: observer, frontmostPid: { frontmostPid })
  }

  func testResultAfterStopDoesNotSeed() {
    let store = makeStore()
    store.start()
    store.stop()
    store.dispatch(.windowsReplaced(pid: 1, []))
    XCTAssertEqual(seededCount, 0)
  }

  func testFocusResultAfterStopDoesNothing() {
    let store = makeStore()
    store.start()
    store.stop()
    store.applyFocus(pid: 1, id: 1, center: CGPoint(x: 5, y: 5))
    XCTAssertNil(store.focusedWindowCenter)
  }

  func testStartStopStartSeedsTheSecondRun() {
    let store = makeStore()
    store.start()
    store.stop()
    store.dispatch(.windowsReplaced(pid: 1, []))
    seededCount = 0
    store.start()
    defer { store.stop() }
    let seeded = expectation(description: "second run seeds")
    Task { @MainActor in
      while self.seededCount == 0 { try? await Task.sleep(nanoseconds: 100_000_000) }
      seeded.fulfill()
    }
    wait(for: [seeded], timeout: 8)
    XCTAssertEqual(seededCount, 1)
  }

  private func window(_ id: UInt64, pid: Int32) -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "", title: "T",
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
  }

  func testWindowListOfOlderRunIsDroppedAndOfNewRunIsAccepted() {
    let store = makeStore()
    store.start()
    let oldRun = store.currentRun
    store.stop()
    store.start()
    defer { store.stop() }
    let pid: Int32 = 424_242
    store.dispatch(
      .appLaunched(AppRecord(pid: pid, bundleID: nil, appName: "Fake", isHidden: false)))
    let before = store.cache
    store.deliverWindows(run: oldRun, pid: pid, windows: [window(1, pid: pid)])
    XCTAssertEqual(store.cache, before)
    store.deliverWindows(run: store.currentRun, pid: pid, windows: [window(1, pid: pid)])
    XCTAssertNotEqual(store.cache, before)
  }

  func testFocusOfOlderRunIsDroppedAndOfNewRunIsAccepted() {
    let front: Int32 = 424_243
    let store = makeStore(frontmostPid: front)
    store.start()
    let oldRun = store.currentRun
    store.stop()
    store.start()
    defer { store.stop() }
    let center = CGPoint(x: 5, y: 5)
    store.deliverFocus(run: oldRun, pid: front, id: 1, center: center)
    XCTAssertNil(store.focusedWindowCenter)
    store.deliverFocus(run: store.currentRun, pid: front, id: 1, center: center)
    XCTAssertEqual(store.focusedWindowCenter, center)
  }

  func testFocusOfAnAppThatIsNotFrontmostIsDropped() {
    let store = makeStore(frontmostPid: 424_243)
    store.start()
    defer { store.stop() }
    store.deliverFocus(run: store.currentRun, pid: 424_244, id: 1, center: CGPoint(x: 5, y: 5))
    XCTAssertNil(store.focusedWindowCenter)
  }

  func testFocusIsDroppedWhenNoAppIsFrontmost() {
    let store = makeStore(frontmostPid: nil)
    store.start()
    defer { store.stop() }
    store.deliverFocus(run: store.currentRun, pid: 424_243, id: 1, center: CGPoint(x: 5, y: 5))
    XCTAssertNil(store.focusedWindowCenter)
  }
}
