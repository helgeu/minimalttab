import XCTest

@testable import minimalttab

final class AppInfoTests: XCTestCase {
  func testVersionStringPrefixesV() {
    XCTAssertEqual(AppInfo.versionString(from: ["CFBundleShortVersionString": "1.2.3"]), "v1.2.3")
  }

  func testVersionStringFallsBackToUnknown() {
    XCTAssertEqual(AppInfo.versionString(from: nil), "unknown")
    XCTAssertEqual(AppInfo.versionString(from: [:]), "unknown")
  }

  func testVersionAndBuildReadTheBundleKeys() {
    let info: [String: Any] = ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "45"]
    XCTAssertEqual(AppInfo.version(from: info), "1.2.3")
    XCTAssertEqual(AppInfo.build(from: info), "45")
  }

  func testVersionAndBuildFallBackToUnknown() {
    XCTAssertEqual(AppInfo.version(from: nil), "unknown")
    XCTAssertEqual(AppInfo.build(from: [:]), "unknown")
  }

  func testAboutLinksPointToTheRepository() {
    XCTAssertEqual(
      AppInfo.aboutLinks.map(\.url.absoluteString),
      [
        "https://github.com/helgeu/minimalttab",
        "https://github.com/helgeu/minimalttab/releases",
        "https://github.com/helgeu/minimalttab/issues",
        "https://github.com/helgeu/minimalttab/blob/main/LICENSE",
      ])
  }

  func testAboutLinksHaveTitles() {
    XCTAssertEqual(
      AppInfo.aboutLinks.map(\.title), ["GitHub", "Releases", "Issues", "MIT license"])
  }
}
