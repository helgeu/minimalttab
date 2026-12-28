import Foundation

struct WindowSnapshot: Codable, Equatable {
  let appName: String
  let bundleID: String?
  let pid: Int32
  let title: String
  let isMinimized: Bool
  let isHidden: Bool
  let windowID: UInt32?
}

/// Schema of `minimalttab --dump-windows` (Debug builds only).
/// `windows` is the window cache. `mru` is the most-recent-first order.
struct WindowDump: Codable, Equatable {
  static let currentSchemaVersion = 1

  let schemaVersion: Int
  let windows: [WindowSnapshot]
  let mru: [WindowSnapshot]

  static let empty = WindowDump(
    schemaVersion: currentSchemaVersion, windows: [], mru: [])

  func jsonData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    return try encoder.encode(self)
  }
}
