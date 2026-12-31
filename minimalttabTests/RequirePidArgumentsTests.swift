import XCTest

@testable import minimalttab

final class RequirePidArgumentsTests: XCTestCase {
  func testNoFlagRequiresAllApps() {
    XCTAssertEqual(RequirePidArguments.parse(["app", "--dump-windows"]), .allApps)
  }

  func testRepeatedFlagCollectsPids() {
    let arguments = ["--require-pid", "12", "--require-pid", "7"]
    XCTAssertEqual(RequirePidArguments.parse(arguments), .pids([12, 7]))
  }

  func testNonNumericValueIsInvalid() {
    guard case .invalid(let message) = RequirePidArguments.parse(["--require-pid", "abc"])
    else { return XCTFail("expected invalid") }
    XCTAssertTrue(message.contains("abc"))
  }

  func testMissingValueIsInvalid() {
    guard case .invalid = RequirePidArguments.parse(["--dump-windows", "--require-pid"])
    else { return XCTFail("expected invalid") }
  }

  func testOneBadValueAmongGoodOnesIsInvalid() {
    guard case .invalid = RequirePidArguments.parse(["--require-pid", "1", "--require-pid", "x"])
    else { return XCTFail("expected invalid") }
  }
}
