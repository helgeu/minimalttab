import XCTest

@testable import minimalttab

final class MRUListTests: XCTestCase {
  func testTouchMovesToFront() {
    XCTAssertEqual(MRUList(order: [1, 2, 3]).touching(3).order, [3, 1, 2])
  }

  func testTouchAddsNewId() {
    XCTAssertEqual(MRUList().touching(5).touching(6).order, [6, 5])
  }

  func testTouchTwiceKeepsOneEntry() {
    XCTAssertEqual(MRUList(order: [1, 2]).touching(2).touching(2).order, [2, 1])
  }

  func testRemovingAnIdKeepsTheOthers() {
    XCTAssertEqual(MRUList(order: [1, 2, 3]).removing(2).order, [1, 3])
    XCTAssertEqual(MRUList(order: [1]).removing(9).order, [1])
  }

  func testInitDropsDuplicates() {
    XCTAssertEqual(MRUList(order: [1, 2, 1, 3, 2]).order, [1, 2, 3])
  }

  func testReconcileDropsGoneAndAppendsNew() {
    XCTAssertEqual(MRUList(order: [3, 1, 2]).reconciled(with: [1, 2, 4, 5]).order, [1, 2, 4, 5])
  }

  func testReconcileKeepsKnownOrder() {
    XCTAssertEqual(MRUList(order: [3, 1, 2]).reconciled(with: [1, 2, 3, 4]).order, [3, 1, 2, 4])
  }

  func testReconcileSeedsEmptyList() {
    XCTAssertEqual(MRUList().reconciled(with: [7, 8]).order, [7, 8])
  }
}
