import XCTest

@testable import minimalttab

final class HiddenWindowScanTests: XCTestCase {
  private func window(_ number: UInt32, subrole: String? = "AXStandardWindow") -> HiddenProbe<Int> {
    .read(
      HiddenRead(
        element: Int(number), windowNumber: number, role: "AXWindow", subrole: subrole))
  }

  private func child(of number: UInt32) -> HiddenProbe<Int> {
    .read(HiddenRead(element: -1, windowNumber: number, role: "AXGroup", subrole: nil))
  }

  /// Runs a scan against a fake app: a dictionary from element id to what the id gives.
  private func scan(
    _ app: [UInt64: HiddenProbe<Int>], state: HiddenPidState = HiddenPidState(),
    wanted: Set<UInt32>
  ) -> HiddenScanCursor<Int> {
    var cursor = HiddenScanCursor<Int>(state: state, wanted: wanted)
    while let id = cursor.nextID { cursor.consume(app[id] ?? .noElement) }
    return cursor
  }

  /// The state after a first scan that saw `AXWindow` elements at these ids.
  private func stateAfter(maxWindowID: UInt64, maxGap: Int = 0) -> HiddenPidState {
    var app: [UInt64: HiddenProbe<Int>] = [maxWindowID: window(900)]
    if maxGap > 0 { app[maxWindowID - UInt64(maxGap)] = window(901) }
    let never: Set<UInt32> = [99_999]
    return HiddenPidState().finishing(scan(app, wanted: never), wanted: never)
  }

  // MARK: acceptance

  func testStandardWindowOfTheListIsAccepted() {
    XCTAssertTrue(
      HiddenAcceptance.accepts(
        role: "AXWindow", subrole: "AXStandardWindow", windowNumber: 5, wanted: [5, 6]))
  }

  func testDialogIsNeverAcceptedForATokenOnlyWindow() {
    XCTAssertFalse(
      HiddenAcceptance.accepts(
        role: "AXWindow", subrole: "AXDialog", windowNumber: 5, wanted: [5]))
  }

  func testUnknownAndMissingSubrolesAreNotAccepted() {
    XCTAssertFalse(
      HiddenAcceptance.accepts(role: "AXWindow", subrole: "AXUnknown", windowNumber: 5, wanted: [5])
    )
    XCTAssertFalse(
      HiddenAcceptance.accepts(role: "AXWindow", subrole: nil, windowNumber: 5, wanted: [5]))
  }

  func testChildElementIsNotAccepted() {
    XCTAssertFalse(
      HiddenAcceptance.accepts(
        role: "AXScrollArea", subrole: "AXStandardWindow", windowNumber: 5, wanted: [5]))
    XCTAssertFalse(
      HiddenAcceptance.accepts(
        role: nil, subrole: "AXStandardWindow", windowNumber: 5, wanted: [5]))
  }

  func testWindowNumberMustBeOneThatIsWanted() {
    XCTAssertFalse(
      HiddenAcceptance.accepts(
        role: "AXWindow", subrole: "AXStandardWindow", windowNumber: 9, wanted: [5]))
    XCTAssertFalse(
      HiddenAcceptance.accepts(
        role: "AXWindow", subrole: "AXStandardWindow", windowNumber: nil, wanted: [5]))
  }

  // MARK: plan

  func testFirstScanStartsAtZeroAndCountsQuietIdsFromTheFirstHit() {
    let plan = HiddenScanPlan(state: HiddenPidState())
    XCTAssertEqual(plan.startID, 0)
    XCTAssertEqual(plan.ceiling, 2048)
    XCTAssertEqual(plan.quietLimit, 256)
    XCTAssertTrue(plan.countsFromFirstHit)
  }

  func testLaterScanStartsAboveTheHighestWindowIDWithTheMinimumQuietLimit() {
    let plan = HiddenScanPlan(state: stateAfter(maxWindowID: 100))
    XCTAssertEqual(plan.startID, 101)
    XCTAssertEqual(plan.quietLimit, 64)
    XCTAssertFalse(plan.countsFromFirstHit)
  }

  func testQuietLimitFollowsTwiceTheLargestGapPlusSixteen() {
    XCTAssertEqual(HiddenScanPlan(state: stateAfter(maxWindowID: 300, maxGap: 50)).quietLimit, 116)
  }

  func testQuietLimitIsClampedToTheMaximum() {
    let plan = HiddenScanPlan(state: stateAfter(maxWindowID: 900, maxGap: 250))
    XCTAssertEqual(plan.quietLimit, HiddenScanPlan.maximumQuietLimit)
  }

  // MARK: cursor

  func testFirstScanSkipsTheEmptyStartAndStopsWhenEveryWantedWindowIsFound() {
    let cursor = scan([42: window(5), 60: window(6)], wanted: [5, 6])
    XCTAssertEqual(cursor.end, .allFound)
    XCTAssertEqual(cursor.found.map(\.number), [5, 6])
    XCTAssertEqual(cursor.found.map(\.id), [42, 60])
    XCTAssertEqual(cursor.idsRead, 61)
  }

  func testFirstScanStopsAfterTheQuietLimitCountedFromTheFirstHit() {
    let cursor = scan([42: window(5)], wanted: [5, 99])
    XCTAssertEqual(cursor.end, .quiet)
    XCTAssertEqual(cursor.idsRead, 43 + 256)
  }

  func testFirstScanWithoutAnyHitEndsAtTheCeiling() {
    let cursor = scan([:], wanted: [5])
    XCTAssertEqual(cursor.end, .ceiling)
    XCTAssertEqual(cursor.idsRead, 2048)
    XCTAssertTrue(cursor.found.isEmpty)
  }

  func testChildElementsKeepTheScanGoingButAreNotFound() {
    let cursor = scan([42: child(of: 5), 200: child(of: 5), 260: window(5)], wanted: [5])
    XCTAssertEqual(cursor.found.map(\.id), [260])
    XCTAssertEqual(cursor.end, .allFound)
  }

  func testMaximumGapGrowsWithTheDistanceBetweenIDsThatHaveAWindowNumber() {
    let cursor = scan([42: window(5), 50: child(of: 5), 200: window(6)], wanted: [5, 6, 99])
    XCTAssertEqual(cursor.maxGap, 150)
    XCTAssertEqual(cursor.maxWindowID, 200)
  }

  func testLaterScanMeasuresTheFirstGapFromTheSavedMaximum() {
    let cursor = scan([150: window(8)], state: stateAfter(maxWindowID: 100), wanted: [8])
    XCTAssertEqual(cursor.maxGap, 50)
    XCTAssertEqual(cursor.found.map(\.id), [150])
  }

  func testLaterScanCountsQuietIdsFromItsStart() {
    let cursor = scan([:], state: stateAfter(maxWindowID: 100), wanted: [8])
    XCTAssertEqual(cursor.end, .quiet)
    XCTAssertEqual(cursor.idsRead, 64)
  }

  func testLaterScanWithALargeGapReadsFarEnoughToFindTheWindow() {
    let state = stateAfter(maxWindowID: 400, maxGap: 237)
    let cursor = scan([400 + 400: window(8)], state: state, wanted: [8])
    XCTAssertEqual(cursor.found.map(\.id), [800])
  }

  func testDialogIsReadButNeverFound() {
    let cursor = scan([42: window(5, subrole: "AXDialog"), 43: window(6)], wanted: [5, 6])
    XCTAssertEqual(cursor.found.map(\.number), [6])
    XCTAssertEqual(cursor.end, .quiet)
  }

  func testWindowThatIsNotWantedIsNotFound() {
    let cursor = scan([42: window(5), 43: window(6)], wanted: [6])
    XCTAssertEqual(cursor.found.map(\.number), [6])
  }

  func testAWindowNumberIsFoundOnce() {
    let cursor = scan([42: window(5), 43: window(5)], wanted: [5, 6])
    XCTAssertEqual(cursor.found.map(\.id), [42])
  }

  func testInvalidElementCountsAsEmptyAndDoesNotStopTheScan() {
    let cursor = scan([42: window(5), 43: .invalid, 44: window(6)], wanted: [5, 6])
    XCTAssertEqual(cursor.found.map(\.number), [5, 6])
    XCTAssertEqual(cursor.end, .allFound)
  }

  func testBusyAppStopsTheScanAndKeepsWhatItFound() {
    let cursor = scan([42: window(5), 43: .busy, 44: window(6)], wanted: [5, 6])
    XCTAssertEqual(cursor.end, .busy)
    XCTAssertEqual(cursor.found.map(\.number), [5])
    XCTAssertNil(cursor.nextID)
  }

  func testNothingWantedMeansNothingToRead() {
    let cursor = scan([42: window(5)], wanted: [])
    XCTAssertNil(cursor.nextID)
    XCTAssertEqual(cursor.idsRead, 0)
  }

  func testChunkedConsumptionGivesTheSameResultAsOneLoop() {
    let app: [UInt64: HiddenProbe<Int>] = [42: window(5), 300: window(6)]
    var cursor = HiddenScanCursor<Int>(state: HiddenPidState(), wanted: [5, 6])
    var turns = 0
    while cursor.end == nil {
      for _ in 0..<16 {
        guard let id = cursor.nextID else { break }
        cursor.consume(app[id] ?? .noElement)
      }
      turns += 1
    }
    XCTAssertGreaterThan(turns, 1)
    XCTAssertEqual(cursor.found.map(\.id), scan(app, wanted: [5, 6]).found.map(\.id))
  }
}
