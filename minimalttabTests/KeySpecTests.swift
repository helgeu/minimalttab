import XCTest

final class KeySpecTests: XCTestCase {
  private func events(_ tokens: [String]) throws -> [PlannedKeyEvent] {
    try KeySpec.parse(tokens).get()
  }

  func testOptionTabSequenceCarriesFlags() throws {
    let result = try events(["opt-down", "tab", "opt-up"])
    XCTAssertEqual(result.map(\.keyCode), [0x3A, 0x30, 0x30, 0x3A])
    XCTAssertEqual(result.map(\.flags), [0x80000, 0x80000, 0x80000, 0])
    XCTAssertEqual(result.map(\.modifier), [.opt, nil, nil, .opt])
  }

  func testShiftTabHoldsShiftAroundTab() throws {
    let result = try events(["opt-down", "shift-tab", "opt-up"])
    XCTAssertEqual(result.map(\.flags), [0x80000, 0xA0000, 0xA0000, 0xA0000, 0x80000, 0])
  }

  func testInvalidTokenFailsWholeSpec() {
    XCTAssertEqual(
      KeySpec.parse(["opt-down", "foo"]), .failure(KeySpecError(message: "unknown key token: foo")))
    XCTAssertThrowsError(try KeySpec.parse(["opt-sideways"]).get())
    XCTAssertThrowsError(try KeySpec.parse(["opt-down", "opt-x"]).get())
  }

  func testHeldAtEnd() throws {
    XCTAssertEqual(KeySpec.heldAtEnd(try events(["opt-down", "tab"])), [.opt])
    XCTAssertEqual(KeySpec.heldAtEnd(try events(["opt-down", "opt-up"])), [])
  }

  func testArguments() {
    XCTAssertEqual(
      KeySpec.parseArguments(["tab", "--delay-ms", "10"]),
      .success(KeysRequest(tokens: ["tab"], delayMs: 10)))
    XCTAssertEqual(
      KeySpec.parseArguments(["tab"]), .success(KeysRequest(tokens: ["tab"], delayMs: 50)))
    XCTAssertThrowsError(try KeySpec.parseArguments(["--delay-ms", "-1", "tab"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["--delay-ms", "x", "tab"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["--delay-ms"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments([]).get())
  }
}
