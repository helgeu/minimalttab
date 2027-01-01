import XCTest

@testable import minimalttab

final class UpdatePolicyTests: XCTestCase {
  private let release = "io.github.helgeu.minimalttab"

  private func decide(
    bundleID: String? = "io.github.helgeu.minimalttab",
    feed: String? = "https://example.test/a.xml",
    key: String? = "key", flavour: BuildFlavour = .release, debugFeedOverride: Bool = false
  ) -> UpdatePolicy {
    UpdatePolicy.decide(
      bundleID: bundleID, feedURL: feed, publicKey: key, flavour: flavour,
      debugFeedOverride: debugFeedOverride)
  }

  func testDebugFlavourIsDisabled() {
    XCTAssertEqual(decide(flavour: .debug), .disabled(.debugBuild))
  }

  func testDevBundleIDIsDisabledEvenInReleaseFlavour() {
    XCTAssertEqual(decide(bundleID: release + ".dev"), .disabled(.debugBuild))
  }

  func testEmptyOrMissingFeedIsDisabled() {
    XCTAssertEqual(decide(feed: ""), .disabled(.noFeed))
    XCTAssertEqual(decide(feed: "  "), .disabled(.noFeed))
    XCTAssertEqual(decide(feed: nil), .disabled(.noFeed))
  }

  func testEmptyOrMissingKeyIsDisabled() {
    XCTAssertEqual(decide(key: ""), .disabled(.noKey))
    XCTAssertEqual(decide(key: nil), .disabled(.noKey))
  }

  func testFeedIsCheckedBeforeKey() {
    XCTAssertEqual(decide(feed: "", key: ""), .disabled(.noFeed))
  }

  func testReleaseWithFeedAndKeyIsEnabled() {
    XCTAssertEqual(decide(), .enabled)
  }

  func testDebugFlavourWithFeedOverrideNeedsFeedAndKey() {
    let dev = release + ".dev"
    XCTAssertEqual(decide(bundleID: dev, flavour: .debug, debugFeedOverride: true), .enabled)
    XCTAssertEqual(
      decide(bundleID: dev, key: "", flavour: .debug, debugFeedOverride: true), .disabled(.noKey))
    XCTAssertEqual(
      decide(bundleID: dev, feed: "", flavour: .debug, debugFeedOverride: true),
      .disabled(.noFeed))
  }

  func testReleaseFlavourIgnoresFeedOverride() {
    XCTAssertEqual(
      decide(bundleID: release + ".dev", flavour: .release, debugFeedOverride: true),
      .disabled(.debugBuild))
  }
}
