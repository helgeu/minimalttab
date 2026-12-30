import XCTest

@testable import minimalttab

final class OffSpaceKeepTests: XCTestCase {
  private func probe(_ id: UInt64, destroyed: Bool = false, code: Int32 = 0) -> KnownWindowProbe {
    KnownWindowProbe(id: id, destroyed: destroyed, readCode: code)
  }

  func testAnsweringWindowIsKept() {
    XCTAssertEqual(OffSpaceKeep.kept([probe(1), probe(2)]), [1, 2])
  }

  func testDestroyedWindowIsDropped() {
    XCTAssertEqual(OffSpaceKeep.kept([probe(1, destroyed: true), probe(2)]), [2])
  }

  func testInvalidElementIsDropped() {
    XCTAssertEqual(OffSpaceKeep.kept([probe(1, code: -25202), probe(2)]), [2])
  }

  func testBusyReadIsDropped() {
    XCTAssertEqual(OffSpaceKeep.kept([probe(1, code: -25204)]), [])
  }

  func testNothingToKeepGivesEmpty() {
    XCTAssertEqual(OffSpaceKeep.kept([]), [])
  }

  func testKeepIsBounded() {
    let probes = (1...UInt64(OffSpaceKeep.limit + 10)).map { probe($0) }
    let kept = OffSpaceKeep.kept(probes)
    XCTAssertEqual(kept.count, OffSpaceKeep.limit)
    XCTAssertEqual(kept.first, 1)
  }
}
