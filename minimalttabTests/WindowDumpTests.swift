import XCTest

@testable import minimalttab

final class WindowDumpTests: XCTestCase {
  func testEmptyDumpEncodesWithSchemaVersion() throws {
    let data = try WindowDump.empty.jsonData()
    let text = try XCTUnwrap(String(bytes: data, encoding: .utf8))
    XCTAssertEqual(
      text,
      """
      {
        "mru" : [

        ],
        "schemaVersion" : 1,
        "windows" : [

        ]
      }
      """)
  }

  func testSnapshotKeysAreSorted() throws {
    let snapshot = WindowSnapshot(
      appName: "A", bundleID: "b.c", pid: 7, title: "T",
      isMinimized: true, isHidden: false, windowID: 42)
    let dump = WindowDump(schemaVersion: 1, windows: [snapshot], mru: [snapshot])
    let text = try XCTUnwrap(String(bytes: try dump.jsonData(), encoding: .utf8))
    let appName = try XCTUnwrap(text.range(of: "\"appName\""))
    let bundle = try XCTUnwrap(text.range(of: "\"bundleID\""))
    let windowID = try XCTUnwrap(text.range(of: "\"windowID\""))
    XCTAssertLessThan(appName.lowerBound, bundle.lowerBound)
    XCTAssertLessThan(bundle.lowerBound, windowID.lowerBound)
  }

  func testDumpSurvivesJsonRoundTrip() throws {
    let snapshot = WindowSnapshot(
      appName: "A", bundleID: nil, pid: 1, title: "", isMinimized: false,
      isHidden: true, windowID: nil)
    let dump = WindowDump(schemaVersion: 1, windows: [snapshot], mru: [])
    let decoded = try JSONDecoder().decode(WindowDump.self, from: try dump.jsonData())
    XCTAssertEqual(decoded, dump)
  }

  func testMakeFromCacheMapsFlags() {
    let info = WindowInfo(
      id: 1, windowID: nil, pid: 9, bundleID: "b.c", appName: "App", title: "T",
      isMinimized: true, isAppHidden: true, role: "AXWindow", subrole: nil)
    let dump = WindowDump.make(from: WindowCache(apps: [:], windows: [info]))
    XCTAssertEqual(dump.schemaVersion, 1)
    XCTAssertEqual(
      dump.windows,
      [
        WindowSnapshot(
          appName: "App", bundleID: "b.c", pid: 9, title: "T", isMinimized: true,
          isHidden: true, windowID: nil)
      ])
    XCTAssertEqual(dump.mru, [])
  }
}
