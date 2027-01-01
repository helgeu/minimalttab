import Foundation

/// The shape a log value must have to reach the Copy Diagnostics text. A value that does not
/// fit the shape of its key becomes `<redacted>`, so a bare name, a path, an address or a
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
  /// An app display name as `AppName.token` writes it. It is free text, so it gets the
  /// generic rule in `isSafeName`.
  case name

  /// The shape of each allowed field name. `DiagnosticsReport.allowedKeys` has the same keys.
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
    "app": .name,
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
    case .name: Self.isSafeName(value)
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

  /// Unicode categories that draw nothing or can change how text reads: control, format
  /// (bidi override, zero-width joiner), surrogate, private use and unassigned.
  private static let hidden: Set<Unicode.GeneralCategory> = [
    .control, .format, .surrogate, .privateUse, .unassigned,
  ]

  /// The generic rule for free text: no whitespace or control character, no mark of a path,
  /// an email address, a quoted or assigned value, an IP address, or a long hex token.
  /// `AppName.token` already writes `_` for space, `=` and `,`, so an app name from the app
  /// has none of them; the rule still checks them for a line that did not come from the app.
  static func isSafeName(_ text: String) -> Bool {
    guard !text.isEmpty, !text.hasPrefix("~") else { return false }
    let forbidden: Set<Character> = ["@", "/", "\\", "=", "\"", ","]
    let plain = text.allSatisfy { character in
      !forbidden.contains(character) && !character.isWhitespace
        && !character.unicodeScalars.contains {
          Self.hidden.contains($0.properties.generalCategory)
        }
    }
    return plain && !isIPv4(text) && !isIPv4WithPort(text) && !isIPv6(text) && !isHexToken(text)
  }

  private static func isIPv4(_ text: String) -> Bool {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    return parts.count == 4 && parts.allSatisfy { $0.count <= 3 && isDigits($0) }
  }

  /// `10.0.0.1:80`: an IPv4 address with a port.
  private static func isIPv4WithPort(_ text: String) -> Bool {
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    return parts.count == 2 && isIPv4(String(parts[0])) && isDigits(parts[1])
  }

  /// Hex digits, `:` and `.` (an embedded IPv4), with at least two `:`. A zone after `%`
  /// (`fe80::1%en0`) is ignored.
  private static func isIPv6(_ text: String) -> Bool {
    let address = text.prefix { $0 != "%" }
    return address.filter { $0 == ":" }.count >= 2
      && address.allSatisfy { $0 == ":" || $0 == "." || ($0.isHexDigit && $0.isASCII) }
  }

  /// Twelve or more hex digits, with an optional `0x` prefix and `-` separators (a UUID).
  private static func isHexToken(_ text: String) -> Bool {
    let body = text.lowercased().hasPrefix("0x") ? text.dropFirst(2) : Substring(text)
    let digits = body.filter { $0 != "-" }
    return digits.count >= 12 && digits.allSatisfy { $0.isHexDigit && $0.isASCII }
  }
}
