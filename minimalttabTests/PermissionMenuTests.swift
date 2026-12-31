import XCTest

@testable import minimalttab

final class PermissionMenuTests: XCTestCase {
  private let pane = PermissionPane(version: MacOSVersion(major: 26, minor: 0))

  func testNotAllowedShowsStatusAndOpenSettings() {
    let items = PermissionMenuItems(state: .notAllowed, pane: pane)
    XCTAssertEqual(items.statusTitle, "Accessibility: Not allowed")
    XCTAssertEqual(items.openSettingsTitle, "Open Accessibility Settings…")
    XCTAssertTrue(items.openSettingsVisible)
  }

  func testAllowedHidesOpenSettings() {
    let items = PermissionMenuItems(state: .allowed, pane: pane)
    XCTAssertEqual(items.statusTitle, "Accessibility: Allowed")
    XCTAssertFalse(items.openSettingsVisible)
  }

  func testRevokeAndRegrantFlipTheItems() {
    let allowed = PermissionMenuItems(state: .allowed, pane: pane)
    let revoked = PermissionMenuItems(state: .notAllowed, pane: pane)
    XCTAssertNotEqual(allowed, revoked)
    XCTAssertEqual(allowed, PermissionMenuItems(state: .allowed, pane: pane))
  }
}
