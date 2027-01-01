import XCTest

final class FullScreenExitTests: XCTestCase {
  func testLastEnteredWindowLeavesFirst() {
    XCTAssertEqual(FullScreenExit.order(entered: ["Alpha", "Beta"]), ["Beta", "Alpha"])
  }

  func testNothingEnteredGivesNoOrder() {
    XCTAssertEqual(FullScreenExit.order(entered: []), [])
  }

  func testToggleOnlyForTitlesThatStayInFullScreen() {
    let state: [String: Bool?] = ["Alpha": true, "Beta": false]
    XCTAssertEqual(
      FullScreenExit.needsToggle(entered: ["Alpha", "Beta"], stillFullScreen: state), ["Alpha"])
  }

  func testUnreadableStateNeverToggles() {
    let state: [String: Bool?] = ["Alpha": nil]
    XCTAssertEqual(
      FullScreenExit.needsToggle(entered: ["Alpha", "Beta"], stillFullScreen: state), [])
  }

  func testToggleKeepsExitOrder() {
    let state: [String: Bool?] = ["Alpha": true, "Beta": true]
    XCTAssertEqual(
      FullScreenExit.needsToggle(entered: ["Alpha", "Beta"], stillFullScreen: state),
      ["Beta", "Alpha"])
  }
}
