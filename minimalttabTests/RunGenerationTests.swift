import XCTest

@testable import minimalttab

final class RunGenerationTests: XCTestCase {
  func testTimerOfCurrentRunIsCurrent() {
    var generation = RunGeneration()
    let run = generation.begin()
    XCTAssertTrue(generation.isCurrent(run))
  }

  func testInvalidateMakesTimerStale() {
    var generation = RunGeneration()
    let run = generation.begin()
    generation.invalidate()
    XCTAssertFalse(generation.isCurrent(run))
  }

  func testTimerOfEarlierRunIsStaleAfterRestart() {
    var generation = RunGeneration()
    let first = generation.begin()
    generation.invalidate()
    let second = generation.begin()
    XCTAssertFalse(generation.isCurrent(first))
    XCTAssertTrue(generation.isCurrent(second))
  }
}
