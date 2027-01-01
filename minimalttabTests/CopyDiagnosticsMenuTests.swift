import AppKit
import XCTest

@testable import minimalttab

@MainActor
final class CopyDiagnosticsMenuTests: XCTestCase {
  func testIdleStateIsTheEnabledItem() {
    XCTAssertEqual(CopyDiagnosticsState.idle.title, "Copy Diagnostics")
    XCTAssertTrue(CopyDiagnosticsState.idle.isEnabled)
  }

  func testCopyingStateShowsCopyingAndIsDisabled() {
    XCTAssertEqual(CopyDiagnosticsState.copying.title, "Copying…")
    XCTAssertFalse(CopyDiagnosticsState.copying.isEnabled)
  }

  private func menu(state: CopyDiagnosticsState = .idle) -> NSMenu {
    let selector = Selector(("noop"))
    return makeStatusMenu(
      version: "1.0", permission: .allowed, loginStatus: .notRegistered, displayEntries: [],
      canForgetSetups: false, updateItems: [], copyDiagnosticsState: state, target: self,
      showAbout: selector, checkForUpdates: selector, toggleAutomaticChecks: selector,
      copyDiagnostics: selector, openSettings: selector, toggleLogin: selector,
      chooseDisplay: selector, forgetSetups: selector)
  }

  func testMenuHasTheCopyDiagnosticsItemWithItsAction() throws {
    let item = try XCTUnwrap(menu().items.first { $0.title == "Copy Diagnostics" })
    XCTAssertTrue(item.isEnabled)
    XCTAssertEqual(item.action, Selector(("noop")))
  }

  func testApplyChangesTheExistingItemInPlace() throws {
    let menu = menu()
    let item = try XCTUnwrap(menu.items.first { $0.title == "Copy Diagnostics" })
    let count = menu.items.count
    applyCopyDiagnostics(.copying, to: menu)
    XCTAssertEqual(menu.items.count, count)
    XCTAssertEqual(item.title, "Copying…")
    XCTAssertFalse(item.isEnabled)
    applyCopyDiagnostics(.idle, to: menu)
    XCTAssertEqual(item.title, "Copy Diagnostics")
    XCTAssertTrue(item.isEnabled)
  }

  func testRebuiltMenuDuringACopyStartsInTheCopyingState() throws {
    let item = try XCTUnwrap(menu(state: .copying).items.first { $0.title == "Copying…" })
    XCTAssertFalse(item.isEnabled)
  }
}
