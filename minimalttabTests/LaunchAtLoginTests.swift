import XCTest

@testable import minimalttab

final class LaunchAtLoginTests: XCTestCase {
  func testCheckedOnlyWhenEnabled() {
    XCTAssertTrue(LaunchAtLogin.isChecked(for: .enabled))
    XCTAssertFalse(LaunchAtLogin.isChecked(for: .notRegistered))
    XCTAssertFalse(LaunchAtLogin.isChecked(for: .requiresApproval))
    XCTAssertFalse(LaunchAtLogin.isChecked(for: .notFound))
  }

  func testMessageOnlyWhenApprovalNeeded() {
    XCTAssertEqual(
      LaunchAtLogin.message(for: .requiresApproval),
      "Allow MinimAltTab in System Settings → General → Login Items & Extensions.")
    XCTAssertNil(LaunchAtLogin.message(for: .enabled))
    XCTAssertNil(LaunchAtLogin.message(for: .notRegistered))
    XCTAssertNil(LaunchAtLogin.message(for: .notFound))
  }

  func testActionPerStatus() {
    XCTAssertEqual(LaunchAtLogin.action(for: .enabled), .unregister)
    XCTAssertEqual(LaunchAtLogin.action(for: .notRegistered), .register)
    XCTAssertEqual(LaunchAtLogin.action(for: .notFound), .register)
    XCTAssertEqual(LaunchAtLogin.action(for: .requiresApproval), .openSettings)
  }

  @MainActor
  func testToggleRunsActionOnFake() {
    let fake = FakeLoginItem(status: .notRegistered)
    performLoginItemToggle(fake)
    XCTAssertEqual(fake.calls, ["register"])
    fake.status = .enabled
    performLoginItemToggle(fake)
    fake.status = .requiresApproval
    performLoginItemToggle(fake)
    XCTAssertEqual(fake.calls, ["register", "unregister", "openSettings"])
  }
}

@MainActor
private final class FakeLoginItem: LoginItemService {
  var status: LoginItemStatus
  var calls: [String] = []
  init(status: LoginItemStatus) { self.status = status }
  func register() throws { calls.append("register") }
  func unregister() throws { calls.append("unregister") }
  func openSettings() { calls.append("openSettings") }
}
