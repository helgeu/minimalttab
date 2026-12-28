import XCTest

@testable import minimalttab

final class PermissionStateTests: XCTestCase {
  func testStateFromTrustedFlag() {
    XCTAssertEqual(PermissionState(isTrusted: true), .allowed)
    XCTAssertEqual(PermissionState(isTrusted: false), .notAllowed)
  }

  func testStatusTitles() {
    XCTAssertEqual(
      Permission.statusTitle(for: .allowed), "Device Control and Data Access: Allowed")
    XCTAssertEqual(
      Permission.statusTitle(for: .notAllowed), "Device Control and Data Access: Not allowed")
  }

  func testOpenSettingsOnlyWhenNotAllowed() {
    XCTAssertTrue(Permission.showsOpenSettings(for: .notAllowed))
    XCTAssertFalse(Permission.showsOpenSettings(for: .allowed))
    XCTAssertEqual(
      Permission.openSettingsTitle, "Open Device Control and Data Access Settings…")
  }

  func testPollsOnlyWhenNotAllowed() {
    XCTAssertTrue(Permission.shouldPoll(for: .notAllowed))
    XCTAssertFalse(Permission.shouldPoll(for: .allowed))
  }
}
