import XCTest

final class InterferenceTests: XCTestCase {
  func testRunOwnedFrontAppIsNoInterference() {
    XCTAssertNil(classifyInterference(frontPid: 10, allowedPids: [10, 11], foreignKeyDowns: 0))
  }

  func testOtherFrontAppIsFocusInterference() {
    XCTAssertEqual(
      classifyInterference(frontPid: 99, allowedPids: [10, 11], foreignKeyDowns: 0),
      .focus(frontPid: 99))
  }

  func testNoFrontAppIsFocusInterference() {
    XCTAssertEqual(
      classifyInterference(frontPid: nil, allowedPids: [10], foreignKeyDowns: 0),
      .focus(frontPid: nil))
  }

  func testForeignKeyPressIsInputInterferenceEvenWhenFocusIsOurs() {
    XCTAssertEqual(
      classifyInterference(frontPid: 10, allowedPids: [10], foreignKeyDowns: 2),
      .input(foreignKeyDowns: 2))
  }

  func testReasonNamesThePid() {
    XCTAssertTrue(Interference.focus(frontPid: 99).reason.contains("99"))
    XCTAssertTrue(Interference.input(foreignKeyDowns: 3).reason.contains("3 key"))
  }
}
