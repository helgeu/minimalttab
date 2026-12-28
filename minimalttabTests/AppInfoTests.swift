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
}
