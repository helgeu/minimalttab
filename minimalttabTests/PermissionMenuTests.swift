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

  func testAllowedAndNotAllowedItemsDiffer() {
    let allowed = PermissionMenuItems(state: .allowed, pane: pane)
    let revoked = PermissionMenuItems(state: .notAllowed, pane: pane)
    XCTAssertNotEqual(allowed, revoked)
    XCTAssertEqual(allowed, PermissionMenuItems(state: .allowed, pane: pane))
  }

  private let panes: [(major: Int, minor: Int, name: String)] = [
    (14, 0, "Accessibility"),
    (26, 0, "Accessibility"),
    (27, 0, "Device Control and Data Access"),
    (27, 1, "Device Control and Data Access"),
    (27, 2, "Device Control and Data Access"),
    (27, 3, "System & App Protection Override"),
    (28, 0, "System & App Protection Override"),
  ]

  func testEveryPaneShowsItsNameInBothStates() {
    for entry in panes {
      let pane = PermissionPane(version: MacOSVersion(major: entry.major, minor: entry.minor))
      let label = "macOS \(entry.major).\(entry.minor)"
      let missing = PermissionMenuItems(state: .notAllowed, pane: pane)
      XCTAssertEqual(missing.statusTitle, "\(entry.name): Not allowed", label)
      XCTAssertEqual(missing.openSettingsTitle, "Open \(entry.name) Settings…", label)
      XCTAssertTrue(missing.openSettingsVisible, label)
      let granted = PermissionMenuItems(state: .allowed, pane: pane)
      XCTAssertEqual(granted.statusTitle, "\(entry.name): Allowed", label)
      XCTAssertFalse(granted.openSettingsVisible, label)
    }
  }
}
