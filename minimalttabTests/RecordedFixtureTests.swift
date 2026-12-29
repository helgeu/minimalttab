import XCTest

@testable import minimalttab

/// Replays AX recordings of the mttFixture app from CI (`scripts/e2e.sh record`).
/// The files hold real OS behaviour. Do not edit them by hand.
final class RecordedFixtureTests: XCTestCase {
  private struct Recording: Decodable {
    struct Entry: Decodable {
      let title: String
      let role: String?
      let subrole: String?
      let isMinimized: Bool
    }
    let macOS: String
    let appHidden: Bool
    let windows: [Entry]
  }

  private let app = AppRecord(pid: 10, bundleID: "fixture", appName: "Fixture", isHidden: false)
  private let ids = ["Alpha": 1, "Beta": 2, "Gamma": 3, "Dialog": 4].mapValues(UInt64.init)

  private func load(_ state: String) throws -> Recording {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures")
    let name = try XCTUnwrap(
      try FileManager.default.contentsOfDirectory(atPath: dir.path)
        .first { $0.hasPrefix("macos-") && $0.hasSuffix("-\(state).json") })
    return try JSONDecoder().decode(
      Recording.self, from: Data(contentsOf: dir.appendingPathComponent(name)))
  }

  private func windows(_ recording: Recording) -> [WindowInfo] {
    recording.windows.map {
      WindowInfo(
        id: ids[$0.title] ?? 99, windowID: nil, pid: 10, bundleID: nil, appName: "",
        title: $0.title, isMinimized: $0.isMinimized, isAppHidden: false, role: $0.role,
        subrole: $0.subrole)
    }
  }

  private func replay(_ states: [String]) throws -> WindowCache {
    var cache = apply(WindowCache(), .appLaunched(app))
    for state in states {
      let recording = try load(state)
      cache = apply(cache, recording.appHidden ? .appHidden(pid: 10) : .appUnhidden(pid: 10))
      cache = apply(cache, .windowsReplaced(pid: 10, windows(recording)))
    }
    return cache
  }

  private func titles(_ cache: WindowCache) -> Set<String> {
    Set(cache.windows.map(\.title))
  }

  func testMinimizedWindowReportsDialogSubrole() throws {
    let beta = try XCTUnwrap(load("minimized").windows.first { $0.title == "Beta" })
    XCTAssertTrue(beta.isMinimized)
    XCTAssertEqual(beta.subrole, "AXDialog")
  }

  func testHiddenAppWindowsReportDialogSubrole() throws {
    let hidden = try load("app-hidden")
    XCTAssertTrue(hidden.appHidden)
    XCTAssertTrue(hidden.windows.allSatisfy { $0.subrole == "AXDialog" })
  }

  func testNormalWindowsAreAllListed() throws {
    XCTAssertEqual(titles(try replay(["normal"])), ["Alpha", "Beta", "Gamma"])
  }

  func testMinimizedStandardWindowStaysListed() throws {
    XCTAssertEqual(titles(try replay(["normal", "minimized"])), ["Alpha", "Beta", "Gamma"])
  }

  func testHiddenStandardWindowsStayListedAndRealDialogStaysOut() throws {
    let cache = try replay(["normal", "minimized", "dialog-visible", "app-hidden"])
    XCTAssertEqual(titles(cache), ["Alpha", "Beta", "Gamma"])
  }

  func testRealDialogIsOutWhileVisible() throws {
    XCTAssertFalse(titles(try replay(["dialog-visible"])).contains("Dialog"))
  }

  func testWithoutHistoryHiddenDialogIsListed() throws {
    XCTAssertTrue(titles(try replay(["app-hidden"])).contains("Dialog"))
  }
}
