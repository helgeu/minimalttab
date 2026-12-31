import XCTest

@testable import minimalttab

@MainActor
final class WindowCacheStoreTests: XCTestCase {
  private var seededCount = 0

  private func makeStore() -> WindowCacheStore {
    var observer = WindowCacheObserver.silent
    observer.seeded = { [weak self] _, _ in
      MainActor.assumeIsolated { self?.seededCount += 1 }
    }
    return WindowCacheStore(observer: observer)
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
}
