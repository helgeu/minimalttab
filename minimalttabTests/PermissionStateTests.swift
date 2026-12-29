import XCTest

@testable import minimalttab

final class PermissionStateTests: XCTestCase {
  func testStateFromTrustedFlag() {
    XCTAssertEqual(PermissionState(isTrusted: true), .allowed)
    XCTAssertEqual(PermissionState(isTrusted: false), .notAllowed)
  }

  private func pane(_ major: Int, _ minor: Int) -> PermissionPane {
    PermissionPane(version: MacOSVersion(major: major, minor: minor))
  }

  func testPaneBoundaries() {
    XCTAssertEqual(pane(14, 0), .accessibility)
    XCTAssertEqual(pane(26, 0), .accessibility)
    XCTAssertEqual(pane(26, 9), .accessibility)
    XCTAssertEqual(pane(27, 0), .deviceControlAndDataAccess)
    XCTAssertEqual(pane(27, 2), .deviceControlAndDataAccess)
    XCTAssertEqual(pane(27, 3), .systemAndAppProtectionOverride)
    XCTAssertEqual(pane(28, 0), .systemAndAppProtectionOverride)
  }

  func testPaneNames() {
    XCTAssertEqual(PermissionPane.accessibility.name, "Accessibility")
    XCTAssertEqual(
      PermissionPane.deviceControlAndDataAccess.name, "Device Control and Data Access")
    XCTAssertEqual(
      PermissionPane.systemAndAppProtectionOverride.name, "System & App Protection Override")
  }

  func testStatusTitles() {
    XCTAssertEqual(
      Permission.statusTitle(for: .allowed, pane: pane(26, 4)), "Accessibility: Allowed")
    XCTAssertEqual(
      Permission.statusTitle(for: .notAllowed, pane: pane(27, 2)),
      "Device Control and Data Access: Not allowed")
    XCTAssertEqual(
      Permission.statusTitle(for: .notAllowed, pane: pane(27, 3)),
      "System & App Protection Override: Not allowed")
  }

  func testOpenSettingsTitles() {
    XCTAssertTrue(Permission.showsOpenSettings(for: .notAllowed))
    XCTAssertFalse(Permission.showsOpenSettings(for: .allowed))
    XCTAssertEqual(Permission.openSettingsTitle(pane: pane(14, 0)), "Open Accessibility Settings…")
    XCTAssertEqual(
      Permission.openSettingsTitle(pane: pane(27, 0)),
      "Open Device Control and Data Access Settings…")
    XCTAssertEqual(
      Permission.openSettingsTitle(pane: pane(28, 0)),
      "Open System & App Protection Override Settings…")
  }

  func testManualStepsOnlyFrom27_3() {
    XCTAssertFalse(pane(26, 9).needsManualSteps)
    XCTAssertFalse(pane(27, 2).needsManualSteps)
    XCTAssertTrue(pane(27, 3).needsManualSteps)
    XCTAssertTrue(pane(28, 0).needsManualSteps)
    let text = Permission.manualStepsText(pane: pane(27, 3))
    XCTAssertTrue(text.contains("+ button"))
    XCTAssertTrue(text.contains("Override System Protections"))
    XCTAssertTrue(text.contains("Allow System & App Protection Override"))
    XCTAssertFalse(text.contains("Bypass"))
  }

  func testPollsOnlyWhenNotAllowed() {
    XCTAssertTrue(Permission.shouldPoll(for: .notAllowed))
    XCTAssertFalse(Permission.shouldPoll(for: .allowed))
  }
}
