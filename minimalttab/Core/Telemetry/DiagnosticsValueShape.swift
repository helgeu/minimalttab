import Foundation

/// The shape a log value must have to reach the Copy Diagnostics text. A value that does not
/// fit the shape of its key becomes `<redacted>`, so a name, a path, an address or a
/// token in a numeric or enum field never passes.
enum DiagnosticsValueShape: Equatable, Sendable {
  /// `-12`, `0`, `4096`.
  case integer
  /// `1.2.3` or `42`.
  case version
  /// Comma-separated integers, or `-` for the empty list.
  case integerList
  /// Comma-separated `pid:count` pairs, or `-`.
  case pairList
  /// Comma-separated `pid:windowServer/cached` entries, or `-`.
  case gapList
  /// An `AXError` number, or `domain:number` for an `ErrorCode`.
  case errorCode
  /// One of the fixed words.
  case word(Set<String>)
  /// The shape of each allowed field name. `DiagnosticsReport.allowedKeys` has the same keys.
  /// Every shape is a number, a list of numbers or a fixed word: no shape takes free text.
  static let byKey: [String: DiagnosticsValueShape] = [
    "version": .version, "build": .version, "macos": .version,
    "apps": .integer, "total": .integer, "pid": .integer, "windows": .integer, "ms": .integer,
    "attempt": .integer, "window": .integer, "count": .integer, "raw": .integer,
    "listed": .integer, "step": .integer, "visible": .integer, "pids": .integer,
    "on_screen": .integer, "steps": .integer,
    "untracked": .integerList, "per_app": .pairList, "gaps": .gapList, "code": .errorCode,
    "attr": .word(Set(WindowAttribute.allCases.map(\.rawValue))),
    "notification": .word(Set(AXNotificationName.allCases.map(\.rawValue))),
    "numbers": .word(Set(WindowNumberSupport.allCases.map(\.rawValue))),
    "reason": .word(
      Set(
        TapDisabledReason.allCases.map(\.rawValue) + UpdateDisabledReason.allCases.map(\.rawValue))
    ),
    "kind": .word(["show", "select", "commit", "hide"]),
    "outcome": .word(
      Set(
        SwitchOutcome.allCases.map(\.rawValue) + HiddenFocusResult.allCases.map(\.rawValue)
          + UnminimizeOutcome.allCases.map(\.rawValue))),
    "allowed": .word(["true", "false"]),
    "subscribed": .word(["true", "false"]),
  ]

  func accepts(_ value: String) -> Bool {
    switch self {
    case .integer: Self.isInteger(value)
    case .version: Self.isVersion(value)
    case .integerList: Self.isList(value, Self.isInteger)
    case .pairList: Self.isList(value) { Self.isSeparated($0, by: ":", Self.isInteger) }
    case .gapList:
      Self.isList(value) { entry in
        Self.isSeparated(entry, by: ":") { rest in
          Self.isSeparated(rest, by: "/", Self.isInteger)
        }
      }
    case .errorCode: Self.isErrorCode(value)
    case .word(let words): words.contains(value)
    }
  }

  private static func isDigits(_ text: Substring) -> Bool {
    !text.isEmpty && text.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
  }

  private static func isInteger(_ text: String) -> Bool {
    let digits = text.hasPrefix("-") ? text.dropFirst() : Substring(text)
    return digits.count <= 20 && isDigits(digits)
  }

  private static func isVersion(_ text: String) -> Bool {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    return parts.count <= 6 && parts.allSatisfy { $0.count <= 9 && isDigits($0) }
  }

  private static func isList(_ text: String, _ item: (String) -> Bool) -> Bool {
    text == "-"
      || text.split(separator: ",", omittingEmptySubsequences: false).allSatisfy {
        item(String($0))
      }
  }

  /// `head<separator>rest`: `head` is an integer and `rest` fits `tail`.
  private static func isSeparated(
    _ text: String, by separator: Character, _ tail: (String) -> Bool
  ) -> Bool {
    guard let index = text.firstIndex(of: separator) else { return false }
    return isInteger(String(text[..<index])) && tail(String(text[text.index(after: index)...]))
  }

  private static func isErrorCode(_ text: String) -> Bool {
    guard let index = text.firstIndex(of: ":") else { return isInteger(text) }
    let domain = String(text[..<index])
    return ErrorCode.Domain(rawValue: domain) != nil
      && isInteger(String(text[text.index(after: index)...]))
  }
}
