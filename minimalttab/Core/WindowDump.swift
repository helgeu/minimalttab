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
/// `windows` is the window cache. `mru` is the same windows, most recent first.
/// Titles are real: the dump stays on the local Mac.
struct WindowDump: Codable, Equatable {
  static let currentSchemaVersion = 1

  let schemaVersion: Int
  let windows: [WindowSnapshot]
  let mru: [WindowSnapshot]

  static let empty = WindowDump(
    schemaVersion: currentSchemaVersion, windows: [], mru: [])

  static func make(from cache: WindowCache) -> WindowDump {
    WindowDump(
      schemaVersion: currentSchemaVersion,
      windows: cache.windows.map(snapshot),
      mru: cache.orderedWindows.map(snapshot))
  }

  private static func snapshot(_ window: WindowInfo) -> WindowSnapshot {
    WindowSnapshot(
      appName: window.appName, bundleID: window.bundleID, pid: window.pid, title: window.title,
      isMinimized: window.isMinimized, isHidden: window.isAppHidden, windowID: window.windowID)
  }

  func jsonData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    return try encoder.encode(self)
  }
}
