import XCTest

final class InterferenceTests: XCTestCase {
  private let none = InputCounts()

  func testOwnFrontAppAndNoInputIsProductFailure() {
    XCTAssertEqual(
      judgeFailure(frontPid: 10, allowedPids: [10, 11], foreign: none), .product(hint: nil))
  }

  func testForeignFrontAppWithoutInputIsProductFailureWithHint() {
    guard case .product(let hint) = judgeFailure(frontPid: 99, allowedPids: [10], foreign: none)
    else { return XCTFail("a foreign front app alone must stay a product failure") }
    XCTAssertTrue(hint?.contains("99") ?? false)
  }

  func testNoFrontAppWithoutInputIsProductFailure() {
    guard case .product = judgeFailure(frontPid: nil, allowedPids: [10], foreign: none)
    else { return XCTFail("no front app alone must stay a product failure") }
  }

  func testForeignFrontAppWithForeignInputIsInconclusive() {
    let verdict = judgeFailure(
      frontPid: 99, allowedPids: [10], foreign: InputCounts(keyDowns: 1))
    guard case .inconclusive(let reason) = verdict else { return XCTFail("expected inconclusive") }
    XCTAssertTrue(reason.contains("1 key press"))
    XCTAssertTrue(reason.contains("99"))
  }

  func testOwnFrontAppWithForeignKeysIsInconclusive() {
    guard
      case .inconclusive = judgeFailure(
        frontPid: 10, allowedPids: [10], foreign: InputCounts(keyDowns: 2))
    else { return XCTFail("foreign key presses must be inconclusive") }
  }

  func testForeignClickAndScrollAreInput() {
    for input in [InputCounts(mouseDowns: 1), InputCounts(scrolls: 3)] {
      guard case .inconclusive = judgeFailure(frontPid: 10, allowedPids: [10], foreign: input)
      else { return XCTFail("expected inconclusive for \(input)") }
    }
  }

  func testForeignInputSubtractsPostedEvents() {
    let baseline = InputCounts(keyDowns: 100, mouseDowns: 5, scrolls: 7)
    let now = InputCounts(keyDowns: 130, mouseDowns: 5, scrolls: 7)
    XCTAssertEqual(
      InputCounts.foreign(baseline: baseline, now: now, posted: InputCounts(keyDowns: 30)), none)
    XCTAssertEqual(
      InputCounts.foreign(baseline: baseline, now: now, posted: InputCounts(keyDowns: 28)),
      InputCounts(keyDowns: 2))
  }

  func testForeignInputNeverGoesBelowZero() {
    XCTAssertEqual(
      InputCounts.foreign(
        baseline: InputCounts(keyDowns: 5), now: InputCounts(keyDowns: 5),
        posted: InputCounts(keyDowns: 3)), none)
  }
}
