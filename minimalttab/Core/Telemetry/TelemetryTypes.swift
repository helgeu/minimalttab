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

  /// Whole milliseconds, rounded to the nearest. A negative duration gives 0. A duration too
  /// large for `Int` gives `Int.max`.
  init(elapsed: Duration) {
    let parts = elapsed.components
    let wholeMilliseconds = (parts.attoseconds + 500_000_000_000_000) / 1_000_000_000_000_000
    let (scaled, scaledOverflow) = parts.seconds.multipliedReportingOverflow(by: 1000)
    let (rounded, sumOverflow) = scaled.addingReportingOverflow(wholeMilliseconds)
    let overflowed = scaledOverflow || sumOverflow
    self.value = overflowed ? (parts.seconds < 0 ? 0 : Int.max) : Int(max(rounded, 0))
  }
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

  /// The name with every character that breaks the line or list format replaced by `_`.
  var token: String {
    let text = String(bytes: utf8, encoding: .utf8) ?? ""
    return String(text.map { $0.isWhitespace || $0 == "=" || $0 == "," || $0.isNewline ? "_" : $0 })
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
  case debug, notice, error
}

enum IntervalName: String, CaseIterable, Sendable {
  case `switch` = "switch"
  case list = "list"
  case render = "render"
  case axRead = "ax.read"
}

enum TapDisabledReason: String, CaseIterable, Sendable {
  case timeout
  case userInput = "user_input"
}

enum SwitchOutcome: String, CaseIterable, Sendable {
  case shown
  case cancelled
  case superseded
}

enum WindowNumberSupport: String, CaseIterable, Sendable {
  case available
  case missing
}

/// How the wait for an un-minimized window ended (`UnminimizeWait.Decision`).
enum UnminimizeOutcome: String, CaseIterable, Sendable {
  case done
  case timedOut = "timed_out"
}

enum HiddenFocusResult: String, CaseIterable, Sendable {
  case focused
  case gaveUp = "gave_up"
}

/// Dotted version numbers, for example `1.2.3`.
struct AppVersion: Equatable, Sendable {
  let parts: [Int]

  init(parts: [Int]) { self.parts = parts }

  /// Reads the digits of each dot-separated part. Other text gives no part.
  init(_ text: String?) {
    parts = (text ?? "").split(separator: ".").compactMap { Int($0.prefix { $0.isNumber }) }
  }

  var token: String { parts.isEmpty ? "0" : parts.map(String.init).joined(separator: ".") }
}

/// An error as domain enum plus code. It never keeps the message text.
struct ErrorCode: Equatable, Sendable {
  enum Domain: String, CaseIterable, Sendable {
    case cocoa, posix, mach, osstatus
    case serviceManagement = "servicemanagement"
    case other
  }

  let domain: Domain
  let code: Int

  init(domain: Domain, code: Int) {
    self.domain = domain
    self.code = code
  }

  init(_ error: Error) {
    let nsError = error as NSError
    switch nsError.domain {
    case NSCocoaErrorDomain: domain = .cocoa
    case NSPOSIXErrorDomain: domain = .posix
    case NSMachErrorDomain: domain = .mach
    case NSOSStatusErrorDomain: domain = .osstatus
    case "SMAppServiceErrorDomain": domain = .serviceManagement
    default: domain = .other
    }
    code = nsError.code
  }

  var token: String { "\(domain.rawValue):\(code)" }
}
