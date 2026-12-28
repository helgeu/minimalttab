import Foundation

enum KeyModifier: String, CaseIterable, Equatable {
  case opt, shift, cmd, ctrl

  var keyCode: UInt16 {
    switch self {
    case .opt: return 0x3A
    case .shift: return 0x38
    case .cmd: return 0x37
    case .ctrl: return 0x3B
    }
  }

  /// Same values as the `CGEventFlags` masks.
  var flagMask: UInt64 {
    switch self {
    case .opt: return 0x0008_0000
    case .shift: return 0x0002_0000
    case .cmd: return 0x0010_0000
    case .ctrl: return 0x0004_0000
    }
  }
}

/// One keyboard event to post. `flags` is the modifier state after the event.
struct PlannedKeyEvent: Equatable {
  let keyCode: UInt16
  let down: Bool
  let modifier: KeyModifier?
  let flags: UInt64
}

struct KeySpecError: Error, Equatable {
  let message: String
}

struct KeysRequest: Equatable {
  let tokens: [String]
  let delayMs: Int
  let expectFrontPid: Int32
}

enum KeySpec {
  static let keyCodes: [String: UInt16] = [
    "tab": 0x30, "esc": 0x35, "return": 0x24, "space": 0x31, "grave": 0x32, "e": 0x0E,
  ]

  static func flags(for held: Set<KeyModifier>) -> UInt64 {
    held.reduce(0) { $0 | $1.flagMask }
  }

  /// Parse the arguments after `keys`: tokens, `--expect-front-pid N` (required),
  /// and an optional `--delay-ms N`.
  static func parseArguments(_ args: [String]) -> Result<KeysRequest, KeySpecError> {
    var delay = 50
    var expectedPid: Int32?
    var tokens: [String] = []
    var index = 0
    while index < args.count {
      if args[index] == "--delay-ms" {
        guard index + 1 < args.count, let value = Int(args[index + 1]), value >= 0 else {
          return .failure(KeySpecError(message: "--delay-ms needs a non-negative integer"))
        }
        delay = value
        index += 2
      } else if args[index] == "--expect-front-pid" {
        guard index + 1 < args.count, let value = Int32(args[index + 1]), value > 0 else {
          return .failure(KeySpecError(message: "--expect-front-pid needs a positive integer"))
        }
        expectedPid = value
        index += 2
      } else {
        tokens.append(args[index])
        index += 1
      }
    }
    guard let expectedPid else {
      return .failure(
        KeySpecError(message: "--expect-front-pid <pid> is required (key safety guard)"))
    }
    guard !tokens.isEmpty else { return .failure(KeySpecError(message: "empty key spec")) }
    return .success(KeysRequest(tokens: tokens, delayMs: delay, expectFrontPid: expectedPid))
  }

  /// Validate the whole spec and return the events. Nothing is posted here.
  /// Tokens: `<key>`, `<modifier>-down`, `<modifier>-up`, `<modifier>-<key>`.
  static func parse(_ tokens: [String]) -> Result<[PlannedKeyEvent], KeySpecError> {
    var held: Set<KeyModifier> = []
    var events: [PlannedKeyEvent] = []

    func modifierEvent(_ modifier: KeyModifier, down: Bool) {
      if down { held.insert(modifier) } else { held.remove(modifier) }
      events.append(
        PlannedKeyEvent(
          keyCode: modifier.keyCode, down: down, modifier: modifier, flags: flags(for: held)))
    }
    func keyEvents(_ code: UInt16) {
      for down in [true, false] {
        events.append(
          PlannedKeyEvent(keyCode: code, down: down, modifier: nil, flags: flags(for: held)))
      }
    }

    for token in tokens {
      let parts = token.split(separator: "-").map(String.init)
      if parts.count == 1, let code = keyCodes[parts[0]] {
        keyEvents(code)
      } else if parts.count == 2, let modifier = KeyModifier(rawValue: parts[0]) {
        if parts[1] == "down" || parts[1] == "up" {
          modifierEvent(modifier, down: parts[1] == "down")
        } else if let code = keyCodes[parts[1]] {
          modifierEvent(modifier, down: true)
          keyEvents(code)
          modifierEvent(modifier, down: false)
        } else {
          return .failure(KeySpecError(message: "unknown key token: \(token)"))
        }
      } else {
        return .failure(KeySpecError(message: "unknown key token: \(token)"))
      }
    }
    return .success(events)
  }

  /// Modifiers that are still down after the events.
  static func heldAtEnd(_ events: [PlannedKeyEvent]) -> Set<KeyModifier> {
    events.reduce(into: Set<KeyModifier>()) { held, event in
      guard let modifier = event.modifier else { return }
      if event.down { held.insert(modifier) } else { held.remove(modifier) }
    }
  }
}
