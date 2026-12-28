import XCTest

@testable import minimalttab

final class WindowDumpTests: XCTestCase {
  func testEmptyDumpEncodesWithSchemaVersion() throws {
    let data = try WindowDump.empty.jsonData()
    let text = String(decoding: data, as: UTF8.self)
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
    let text = String(decoding: try dump.jsonData(), as: UTF8.self)
    let appName = try XCTUnwrap(text.range(of: "\"appName\""))
    let bundle = try XCTUnwrap(text.range(of: "\"bundleID\""))
    let windowID = try XCTUnwrap(text.range(of: "\"windowID\""))
    XCTAssertLessThan(appName.lowerBound, bundle.lowerBound)
    XCTAssertLessThan(bundle.lowerBound, windowID.lowerBound)
  }

  func testRoundTrip() throws {
    let snapshot = WindowSnapshot(
      appName: "A", bundleID: nil, pid: 1, title: "", isMinimized: false,
      isHidden: true, windowID: nil)
    let dump = WindowDump(schemaVersion: 1, windows: [snapshot], mru: [])
    let decoded = try JSONDecoder().decode(WindowDump.self, from: try dump.jsonData())
    XCTAssertEqual(decoded, dump)
  }
}
