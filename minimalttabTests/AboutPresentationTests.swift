import XCTest

@testable import minimalttab

final class AboutPresentationTests: XCTestCase {
  private let steps = AboutPresentation.steps

  func testActivationIsRequestedFirst() {
    XCTAssertEqual(steps.first, .requestActivation)
  }

  func testPanelIsShownBeforeItIsLifted() throws {
    let show = try XCTUnwrap(steps.firstIndex(of: .orderFrontPanel))
    let lift = try XCTUnwrap(steps.firstIndex(of: .liftAboveOtherApps))
    XCTAssertLessThan(show, lift)
  }

  func testPanelIsRaisedWithoutWaitingForActivation() throws {
    // Activation is a request and can be refused, so no step depends on it.
    let lift = try XCTUnwrap(steps.firstIndex(of: .liftAboveOtherApps))
    XCTAssertLessThan(lift, try XCTUnwrap(steps.firstIndex(of: .makeKey)))
    XCTAssertLessThan(lift, try XCTUnwrap(steps.firstIndex(of: .orderFrontRegardless)))
  }

  func testLevelIsRestoredLastAndAfterADelay() {
    XCTAssertEqual(steps.last, .restoreLevel)
    XCTAssertGreaterThan(AboutPresentation.restoreDelay, 0)
  }

  func testEveryStepRunsOnce() {
    XCTAssertEqual(Set(steps).count, steps.count)
  }

  func testPickPanelPrefersTheAboutWindow() {
    let list = [
      AboutWindowCandidate(className: "NSWindow", isVisible: true, isTitled: true),
      AboutWindowCandidate(className: "NSAboutPanel", isVisible: true, isTitled: true),
      AboutWindowCandidate(className: "NSWindow", isVisible: true, isTitled: true),
    ]
    XCTAssertEqual(AboutPresentation.pickPanel(from: list), 1)
  }

  func testPickPanelFallsBackToTheNewestShownTitledWindow() {
    let list = [
      AboutWindowCandidate(className: "NSWindow", isVisible: true, isTitled: true),
      AboutWindowCandidate(className: "NSPanel", isVisible: true, isTitled: false),
      AboutWindowCandidate(className: "NSWindow", isVisible: true, isTitled: true),
    ]
    XCTAssertEqual(AboutPresentation.pickPanel(from: list), 2)
  }

  func testPickPanelIgnoresHiddenWindowsAndAnEmptyList() {
    let hidden = [AboutWindowCandidate(className: "NSAboutPanel", isVisible: false, isTitled: true)]
    XCTAssertNil(AboutPresentation.pickPanel(from: hidden))
    XCTAssertNil(AboutPresentation.pickPanel(from: []))
  }

  func testPanelLevelIsNormalAfterTwoOpensWithinTheDelay() {
    var level = AboutPanelLevel()
    level.lift()
    level.lift()
    XCTAssertEqual(level.current, .floating)
    level.restore()
    XCTAssertEqual(level.current, .normal)
  }

  func testPanelLevelRestoreWithoutAnOpenIsNormal() {
    var level = AboutPanelLevel()
    level.restore()
    XCTAssertEqual(level.current, .normal)
  }
}
