import XCTest

@testable import minimalttab

final class SpaceRefreshTests: XCTestCase {
  func testKnownWindowThatTheListOmitsIsACandidate() {
    XCTAssertEqual(SpaceRefresh.omitted(listed: [1], known: [1, 2], created: []), [2])
  }

  func testCreatedWindowThatTheListOmitsIsACandidate() {
    XCTAssertEqual(SpaceRefresh.omitted(listed: [1], known: [1], created: [3]), [3])
  }

  func testListedWindowIsNotACandidate() {
    XCTAssertEqual(SpaceRefresh.omitted(listed: [1, 3], known: [1], created: [3]), [])
  }

  func testWindowThatIsKnownAndCreatedAppearsOnce() {
    XCTAssertEqual(SpaceRefresh.omitted(listed: [], known: [2], created: [2, 3, 3]), [2, 3])
  }

  func testKnownWindowsComeBeforeCreatedWindows() {
    XCTAssertEqual(SpaceRefresh.omitted(listed: [], known: [5, 4], created: [1]), [5, 4, 1])
  }

  func testSameElementTwiceIsAddedOnce() {
    let once = SpaceRefresh.appendingDistinct(7, to: [], same: ==)
    XCTAssertEqual(SpaceRefresh.appendingDistinct(7, to: once, same: ==), [7])
  }

  func testDifferentElementsAreBothKeptInOrder() {
    let items = SpaceRefresh.appendingDistinct(8, to: [7], same: ==)
    XCTAssertEqual(SpaceRefresh.appendingDistinct(9, to: items, same: ==), [7, 8, 9])
  }
}
