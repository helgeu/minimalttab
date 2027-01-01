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

  func testArgumentsParseDelayAndRequiredPid() {
    XCTAssertEqual(
      KeySpec.parseArguments(["tab", "--delay-ms", "10", "--expect-front-pid", "7"]),
      .success(KeysRequest(tokens: ["tab"], delayMs: 10, expectFrontPid: 7)))
    XCTAssertEqual(
      KeySpec.parseArguments(["tab", "--expect-front-pid", "7"]),
      .success(KeysRequest(tokens: ["tab"], delayMs: 50, expectFrontPid: 7)))
    XCTAssertThrowsError(
      try KeySpec.parseArguments(["--delay-ms", "-1", "tab", "--expect-front-pid", "7"]).get())
    XCTAssertThrowsError(
      try KeySpec.parseArguments(["--delay-ms", "x", "tab", "--expect-front-pid", "7"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["--delay-ms"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["--expect-front-pid", "7"]).get())
  }

  func testExpectedFrontPidIsMandatory() {
    XCTAssertEqual(
      KeySpec.parseArguments(["tab"]),
      .failure(KeySpecError(message: "--expect-front-pid <pid> is required (key safety guard)")))
    XCTAssertThrowsError(try KeySpec.parseArguments(["tab", "--expect-front-pid", "0"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["tab", "--expect-front-pid", "abc"]).get())
    XCTAssertThrowsError(try KeySpec.parseArguments(["tab", "--expect-front-pid"]).get())
  }

  func testOptionEKeyToken() throws {
    let result = try events(["opt-e", "e"])
    XCTAssertEqual(result.map(\.keyCode), [0x3A, 0x0E, 0x0E, 0x3A, 0x0E, 0x0E])
  }
}
