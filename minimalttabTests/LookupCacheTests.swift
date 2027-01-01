import XCTest

@testable import minimalttab

final class LookupCacheTests: XCTestCase {
  func testUnknownKeyHasNoValue() {
    let cache = LookupCache<PanelIconSource, String>()
    XCTAssertNil(cache.value(for: .runningApp(pid: 1)))
    XCTAssertEqual(cache.count, 0)
  }

  func testStoredValueIsReturnedForTheSameKeyOnly() {
    var cache = LookupCache<PanelIconSource, String>()
    cache.store("one", for: .runningApp(pid: 1))
    cache.store("notes", for: .bundleID("com.apple.Notes"))
    XCTAssertEqual(cache.value(for: .runningApp(pid: 1)), "one")
    XCTAssertEqual(cache.value(for: .bundleID("com.apple.Notes")), "notes")
    XCTAssertNil(cache.value(for: .runningApp(pid: 2)))
    XCTAssertEqual(cache.count, 2)
  }

  func testStoreReplacesTheValue() {
    var cache = LookupCache<PanelIconSource, String>()
    cache.store("old", for: .symbol)
    cache.store("new", for: .symbol)
    XCTAssertEqual(cache.value(for: .symbol), "new")
    XCTAssertEqual(cache.count, 1)
  }

  func testRemoveDropsOnlyThatKey() {
    var cache = LookupCache<PanelIconSource, String>()
    cache.store("one", for: .runningApp(pid: 1))
    cache.store("two", for: .runningApp(pid: 2))
    cache.remove(.runningApp(pid: 1))
    XCTAssertNil(cache.value(for: .runningApp(pid: 1)))
    XCTAssertEqual(cache.value(for: .runningApp(pid: 2)), "two")
    cache.remove(.runningApp(pid: 99))
    XCTAssertEqual(cache.count, 1)
  }

  func testStoreWithCurrentGenerationStores() {
    var cache = LookupCache<PanelIconSource, String>()
    let key = PanelIconSource.runningApp(pid: 1)
    let generation = cache.generation(for: key)
    XCTAssertTrue(cache.store("one", for: key, ifGeneration: generation))
    XCTAssertEqual(cache.value(for: key), "one")
  }

  func testLateStoreAfterRemoveIsDropped() {
    var cache = LookupCache<PanelIconSource, String>()
    let key = PanelIconSource.runningApp(pid: 1)
    let generation = cache.generation(for: key)
    cache.remove(key)
    XCTAssertFalse(cache.store("late", for: key, ifGeneration: generation))
    XCTAssertNil(cache.value(for: key))
    XCTAssertEqual(cache.count, 0)
  }

  func testRemoveOfAnotherKeyKeepsTheGeneration() {
    var cache = LookupCache<PanelIconSource, String>()
    let key = PanelIconSource.runningApp(pid: 1)
    let generation = cache.generation(for: key)
    cache.remove(.runningApp(pid: 2))
    XCTAssertTrue(cache.store("one", for: key, ifGeneration: generation))
  }

  func testLoadThatStartsAfterRemoveStores() {
    var cache = LookupCache<PanelIconSource, String>()
    let key = PanelIconSource.runningApp(pid: 1)
    cache.remove(key)
    let generation = cache.generation(for: key)
    XCTAssertTrue(cache.store("reused pid", for: key, ifGeneration: generation))
    XCTAssertEqual(cache.value(for: key), "reused pid")
  }

  func testEachRemoveRaisesTheGeneration() {
    var cache = LookupCache<PanelIconSource, String>()
    let key = PanelIconSource.runningApp(pid: 1)
    cache.remove(key)
    let first = cache.generation(for: key)
    cache.remove(key)
    XCTAssertNotEqual(cache.generation(for: key), first)
  }
}
