import Foundation

/// A running app as the system reports it. `AppName` is built only from this record.
struct RunningAppRecord: Equatable, Sendable {
  let pid: Int32
  let displayName: String
}

struct Pid: Equatable, Sendable {
  let value: Int32
  init(_ value: Int32) { self.value = value }
}

struct Count: Equatable, Sendable {
  let value: Int
  init(_ value: Int) { self.value = value }
}

struct Milliseconds: Equatable, Sendable {
  let value: Int
  init(_ value: Int) { self.value = value }
}

struct Attempt: Equatable, Sendable {
  let value: Int
  init(_ value: Int) { self.value = value }
}

/// The per-session id of a cached window. It is a number, never a title.
struct WindowRef: Equatable, Sendable {
  let value: UInt64
  init(_ value: UInt64) { self.value = value }
}

/// `AXError.rawValue`.
struct AXCode: Equatable, Sendable {
  let value: Int32
  init(_ value: Int32) { self.value = value }
}

struct PidCount: Equatable, Sendable {
  let pid: Pid
  let count: Count
}

/// An app with more window-server windows than cached windows.
struct PidGap: Equatable, Sendable {
  let pid: Pid
  let windowServer: Count
  let cached: Count
}

/// An app display name. It has no `init(String)`: only a running-app record makes one.
/// It keeps UTF-8 bytes, not a `String`, so no event carries a `String` value.
struct AppName: Equatable, Sendable {
  private let utf8: [UInt8]

  init(_ app: RunningAppRecord) {
    utf8 = Array(app.displayName.utf8)
  }

  /// The name with every character that breaks the line format replaced by `_`.
  var token: String {
    let text = String(decoding: utf8, as: UTF8.self)
    return String(text.map { $0.isWhitespace || $0 == "=" || $0.isNewline ? "_" : $0 })
  }
}

enum AXNotificationName: String, CaseIterable, Sendable {
  case windowCreated = "window_created"
  case applicationHidden = "application_hidden"
  case applicationShown = "application_shown"
  case focusedWindowChanged = "focused_window_changed"
  case elementDestroyed = "element_destroyed"
  case titleChanged = "title_changed"
  case windowMiniaturized = "window_miniaturized"
  case windowDeminiaturized = "window_deminiaturized"
  case other = "other"
}

enum TelemetryLevel: Sendable {
  case debug, info, notice, error
}

enum IntervalName: String, CaseIterable, Sendable {
  case `switch` = "switch"
  case list = "list"
  case render = "render"
  case axRead = "ax.read"
}
