import XCTest

@testable import minimalttab

final class OffSpaceKeepTests: XCTestCase {
  private func probe(
    _ id: UInt64, destroyed: Bool = false, code: Int32 = 0, since: Int? = nil
  ) -> KnownWindowProbe {
    KnownWindowProbe(id: id, destroyed: destroyed, readCode: code, failingSinceMilliseconds: since)
  }

  private func kept(_ probes: [KnownWindowProbe], now: Int = 1_000_000) -> [UInt64] {
    OffSpaceKeep.decide(probes, nowMilliseconds: now).filter(\.keep).map(\.id)
  }

  func testAnsweringWindowIsKept() {
    XCTAssertEqual(kept([probe(1), probe(2)]), [1, 2])
  }

  func testDestroyedWindowIsDropped() {
    XCTAssertEqual(kept([probe(1, destroyed: true), probe(2)]), [2])
  }

  func testInvalidElementIsDropped() {
    XCTAssertEqual(kept([probe(1, code: -25202), probe(2)]), [2])
  }

  func testFirstTransientFailureKeepsTheWindowAndStartsTheClock() {
    let decisions = OffSpaceKeep.decide([probe(1, code: -25204)], nowMilliseconds: 5_000)
    XCTAssertEqual(decisions, [KeepDecision(id: 1, keep: true, failingSinceMilliseconds: 5_000)])
  }

  func testTransientFailureWithinTheGraceIsKept() {
    let since = 1_000
    let now = since + OffSpaceKeep.transientGraceMilliseconds - 1
    let decisions = OffSpaceKeep.decide(
      [probe(1, code: -25204, since: since)], nowMilliseconds: now)
    XCTAssertEqual(decisions, [KeepDecision(id: 1, keep: true, failingSinceMilliseconds: since)])
  }

  func testTransientFailureBeyondTheGraceIsDropped() {
    let since = 1_000
    let now = since + OffSpaceKeep.transientGraceMilliseconds
    XCTAssertEqual(kept([probe(1, code: -25204, since: since)], now: now), [])
  }

  func testSuccessfulReadResetsTheClock() {
    let decisions = OffSpaceKeep.decide([probe(1, since: 1_000)], nowMilliseconds: 9_000_000)
    XCTAssertEqual(decisions, [KeepDecision(id: 1, keep: true, failingSinceMilliseconds: nil)])
  }

  func testNothingToKeepGivesEmpty() {
    XCTAssertEqual(OffSpaceKeep.decide([], nowMilliseconds: 0), [])
  }

  func testKeepIsBounded() {
    let probes = (1...UInt64(OffSpaceKeep.limit + 10)).map { probe($0) }
    let result = kept(probes)
    XCTAssertEqual(result.count, OffSpaceKeep.limit)
    XCTAssertEqual(result.first, 1)
  }
}
