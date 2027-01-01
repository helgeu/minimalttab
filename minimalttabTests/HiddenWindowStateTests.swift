import XCTest

@testable import minimalttab

final class HiddenWindowStateTests: XCTestCase {
  private func read(_ number: UInt32, role: String = "AXWindow") -> HiddenProbe<Int> {
    .read(
      HiddenRead(
        element: Int(number), windowNumber: number, role: role, subrole: "AXStandardWindow"))
  }

  private func finished(
    _ app: [UInt64: HiddenProbe<Int>], wanted: Set<UInt32>, from state: HiddenPidState = .init()
  ) -> HiddenPidState {
    var cursor = HiddenScanCursor<Int>(state: state, wanted: wanted)
    while let id = cursor.nextID { cursor.consume(app[id] ?? .noElement) }
    return state.finishing(cursor, wanted: wanted)
  }

  // MARK: demand

  func testOnlyLayerZeroWindowsOfAtLeast100By100CanBeRealWindows() {
    let rows = [
      SystemWindowRow(number: 1, pid: 10, layer: 0, width: 800, height: 600),
      SystemWindowRow(number: 2, pid: 10, layer: 0, width: 99, height: 600),
      SystemWindowRow(number: 3, pid: 10, layer: 0, width: 800, height: 99),
      SystemWindowRow(number: 4, pid: 10, layer: 3, width: 800, height: 600),
      SystemWindowRow(number: 5, pid: 11, layer: 0, width: 100, height: 100),
    ]
    XCTAssertEqual(HiddenWindowDemand.candidates(in: rows), [10: [1], 11: [5]])
  }

  // MARK: state

  func testWantedSkipsPublishedMappedAndRuledOutWindows() {
    let state = finished([42: read(5)], wanted: [5, 6])  // 5 mapped, 6 a ghost after the scan
    XCTAssertEqual(state.windows, [5: 42])
    XCTAssertEqual(state.ghosts, [6])
    XCTAssertEqual(state.wanted(present: [4, 5, 6, 7, 8], published: [4]), [7, 8])
  }

  func testPruneForgetsWindowsAndGhostsThatTheSystemListLost() {
    let state = finished([42: read(5)], wanted: [5, 6])
    let pruned = state.pruned(present: [6])
    XCTAssertTrue(pruned.windows.isEmpty)
    XCTAssertEqual(pruned.ghosts, [6])
    XCTAssertEqual(pruned.maxWindowID, 42)
  }

  func testAStaleWindowCanBeFoundAgainAfterTheWorkerDropsIt() {
    let state = finished([42: read(5)], wanted: [5])
    XCTAssertTrue(state.wanted(present: [5], published: []).isEmpty)
    let dropped = state.removing(numbers: [5])
    XCTAssertEqual(dropped.wanted(present: [5], published: []), [5])
  }

  func testClearingGhostsLooksAgain() {
    let state = finished([:], wanted: [6])
    XCTAssertEqual(state.ghosts, [6])
    XCTAssertEqual(state.clearingGhosts().wanted(present: [6], published: []), [6])
  }

  func testCompleteScanMakesMissingWindowsGhostsButAnEarlyStopDoesNot() {
    let complete = finished([42: read(5)], wanted: [5, 6])
    XCTAssertEqual(complete.ghosts, [6])
    let allFound = finished([42: read(5), 43: read(6)], wanted: [5, 6])
    XCTAssertTrue(allFound.ghosts.isEmpty)
  }

  func testBusyScanKeepsWhatItFoundAndRulesNothingOut() {
    let state = finished([42: read(5), 43: .busy], wanted: [5, 6])
    XCTAssertEqual(state.windows, [5: 42])
    XCTAssertTrue(state.ghosts.isEmpty)
  }

  func testStateRemembersTheHighestWindowIDAndTheLargestGap() {
    let state = finished(
      [42: read(5), 50: read(6, role: "AXGroup"), 300: read(7)], wanted: [5, 7, 99])
    XCTAssertEqual(state.maxWindowID, 300)
    XCTAssertEqual(state.maxGap, 250)
  }

  func testSecondScanReadsOnlyIDsAboveTheFirst() {
    let first = finished([42: read(5)], wanted: [5])
    var cursor = HiddenScanCursor<Int>(state: first, wanted: [6])
    XCTAssertEqual(cursor.nextID, 43)
    cursor.consume(read(6))
    XCTAssertEqual(cursor.found.map(\.id), [43])
  }

  // MARK: tally

  func testTallyFinishesWhenEveryAppAnsweredAndCountsOnlyScannedApps() {
    var tally = HiddenScanTally(waiting: 3)
    tally.record(HiddenScanSummary(scanned: true, windows: 2))
    tally.record(.skipped)
    XCTAssertFalse(tally.isDone)
    tally.record(HiddenScanSummary(scanned: true, windows: 1))
    XCTAssertTrue(tally.isDone)
    XCTAssertEqual(tally.scanned, 2)
    XCTAssertEqual(tally.windows, 3)
  }
}
