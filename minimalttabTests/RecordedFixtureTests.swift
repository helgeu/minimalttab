import XCTest

@testable import minimalttab

/// Replays AX recordings of the mttFixture app from CI (`scripts/e2e.sh record`).
/// The files hold real OS behaviour. Do not edit them by hand.
final class RecordedFixtureTests: XCTestCase {
  private struct RecordedWindow: Decodable {
    let title: String
    let role: String?
    let subrole: String?
    let isMinimized: Bool
  }

  private struct Recording: Decodable {
    let macOS: String
    let appHidden: Bool
    let windows: [RecordedWindow]
  }

  private let app = AppRecord(pid: 10, bundleID: "fixture", appName: "Fixture", isHidden: false)
  private let ids = ["Alpha": 1, "Beta": 2, "Gamma": 3, "Dialog": 4].mapValues(UInt64.init)

  private let fixturesDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Fixtures")

  private func versions() throws -> [String] {
    let names = try FileManager.default.contentsOfDirectory(atPath: fixturesDir.path)
    let found = Set(names.compactMap { $0.hasPrefix("macos-") ? $0.split(separator: "-")[1] : nil })
    return found.map(String.init).sorted()
  }

  private func load(_ state: String, version: String) throws -> Recording {
    let url = fixturesDir.appendingPathComponent("macos-\(version)-\(state).json")
    return try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
  }

  private func windows(_ recording: Recording) -> [WindowInfo] {
    recording.windows.map {
      WindowInfo(
        id: ids[$0.title] ?? 99, windowID: nil, pid: 10, bundleID: nil, appName: "",
        title: $0.title, isMinimized: $0.isMinimized, isAppHidden: false, role: $0.role,
        subrole: $0.subrole)
    }
  }

  private func replay(_ states: [String], version: String) throws -> WindowCache {
    var cache = apply(WindowCache(), .appLaunched(app))
    for state in states {
      let recording = try load(state, version: version)
      cache = apply(cache, recording.appHidden ? .appHidden(pid: 10) : .appUnhidden(pid: 10))
      cache = apply(cache, .windowsReplaced(pid: 10, windows(recording)))
    }
    return cache
  }

  private func titles(_ cache: WindowCache) -> Set<String> {
    Set(cache.windows.map(\.title))
  }

  func testMinimizedWindowReportsDialogSubrole() throws {
    for version in try versions() {
      let beta = try XCTUnwrap(
        load("minimized", version: version).windows.first { $0.title == "Beta" })
      XCTAssertTrue(beta.isMinimized)
      XCTAssertEqual(beta.subrole, "AXDialog")
    }
  }

  func testHiddenAppWindowsReportDialogSubrole() throws {
    for version in try versions() {
      let hidden = try load("app-hidden", version: version)
      XCTAssertTrue(hidden.appHidden)
      XCTAssertTrue(hidden.windows.allSatisfy { $0.subrole == "AXDialog" })
    }
  }

  func testNormalWindowsAreAllListed() throws {
    for version in try versions() {
      XCTAssertEqual(titles(try replay(["normal"], version: version)), ["Alpha", "Beta", "Gamma"])
    }
  }

  func testMinimizedStandardWindowStaysListed() throws {
    for version in try versions() {
      XCTAssertEqual(
        titles(try replay(["normal", "minimized"], version: version)), ["Alpha", "Beta", "Gamma"])
    }
  }

  func testHiddenStandardWindowsStayListedAndRealDialogStaysOut() throws {
    for version in try versions() {
      let cache = try replay(
        ["normal", "minimized", "dialog-visible", "app-hidden"], version: version)
      XCTAssertEqual(titles(cache), ["Alpha", "Beta", "Gamma"])
    }
  }

  func testRealDialogIsOutWhileVisible() throws {
    for version in try versions() {
      XCTAssertFalse(titles(try replay(["dialog-visible"], version: version)).contains("Dialog"))
    }
  }

  func testWithoutHistoryHiddenDialogIsListed() throws {
    for version in try versions() {
      XCTAssertTrue(titles(try replay(["app-hidden"], version: version)).contains("Dialog"))
    }
  }

  func testAtLeastOneRecordedVersionExists() throws {
    XCTAssertFalse(try versions().isEmpty)
  }
}
