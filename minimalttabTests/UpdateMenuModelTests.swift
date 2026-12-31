import XCTest

@testable import minimalttab

final class UpdateMenuModelTests: XCTestCase {
  private func make(
    _ policy: UpdatePolicy = .enabled, canCheck: Bool = true, automatic: Bool = false,
    available: String? = nil
  ) -> UpdateMenuState {
    UpdateMenuState.make(
      UpdateMenuInput(
        policy: policy, canCheck: canCheck, automaticChecks: automatic, availableVersion: available)
    )
  }

  func testDebugShowsDisabledItemsAndNoDot() {
    let state = make(.disabled(.debugBuild), available: "9.9.9")
    XCTAssertEqual(
      state.items.map(\.title),
      [
        "Updates are off in MinimAltTab Dev", "Check for Updates…", "Check automatically",
      ])
    XCTAssertTrue(state.items.allSatisfy { !$0.isEnabled && !$0.isChecked })
    XCTAssertFalse(state.showDot)
  }

  func testNoFeedAndNoKeyAreDisabled() {
    for reason in [UpdateDisabledReason.noFeed, .noKey] {
      let state = make(.disabled(reason))
      XCTAssertTrue(state.items.allSatisfy { !$0.isEnabled })
      XCTAssertEqual(state.items.first?.title, "Updates are not set up in this build")
    }
  }

  func testEnabledWithAutomaticChecksOff() {
    let state = make(automatic: false)
    XCTAssertEqual(state.items.map(\.title), ["Check for Updates…", "Check automatically"])
    XCTAssertEqual(state.items.map(\.isEnabled), [true, true])
    XCTAssertEqual(state.items.map(\.isChecked), [false, false])
    XCTAssertFalse(state.showDot)
  }

  func testEnabledWithAutomaticChecksOn() {
    XCTAssertEqual(make(automatic: true).items.map(\.isChecked), [false, true])
  }

  func testCheckIsDisabledWhileSparkleCannotCheck() {
    XCTAssertFalse(make(canCheck: false).items[0].isEnabled)
  }

  func testAvailableUpdateChangesTitleAndShowsDot() {
    let state = make(canCheck: false, available: "1.2.3")
    XCTAssertEqual(state.items[0].title, "Update to 1.2.3…")
    XCTAssertEqual(state.items[0].action, .checkForUpdates)
    XCTAssertTrue(state.items[0].isEnabled)
    XCTAssertTrue(state.showDot)
  }

  func testSessionFinishedClearsReminder() {
    var reminder = UpdateReminder()
    reminder.updateFound(version: "1.2.3", userInitiated: false, driverShowsIt: false)
    XCTAssertEqual(reminder.version, "1.2.3")
    reminder.sessionFinished()
    XCTAssertNil(reminder.version)
    XCTAssertFalse(make(available: reminder.version).showDot)
  }

  func testReminderIgnoresUserInitiatedAndDriverShownUpdates() {
    var reminder = UpdateReminder()
    reminder.updateFound(version: "1.2.3", userInitiated: true, driverShowsIt: false)
    reminder.updateFound(version: "1.2.3", userInitiated: false, driverShowsIt: true)
    XCTAssertNil(reminder.version)
  }
}
