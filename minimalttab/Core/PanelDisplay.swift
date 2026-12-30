import Foundation

struct DisplayID: Hashable, Sendable {
  let uuid: String
}

struct DisplayInfo: Equatable, Sendable {
  let id: DisplayID
  let name: String
}

enum DisplayChoice: Equatable, Sendable {
  case active
  case main
  case display(DisplayID)

  private static let displayPrefix = "display:"

  var stored: String {
    switch self {
    case .active: return "active"
    case .main: return "main"
    case .display(let id): return Self.displayPrefix + id.uuid
    }
  }

  /// Unknown or empty text gives `.active`, the default.
  init(stored: String?) {
    switch stored {
    case "main":
      self = .main
    case .some(let text)
    where text.hasPrefix(Self.displayPrefix) && text.count > Self.displayPrefix.count:
      self = .display(DisplayID(uuid: String(text.dropFirst(Self.displayPrefix.count))))
    default:
      self = .active
    }
  }
}

struct DisplayMenuEntry: Equatable, Sendable {
  let title: String
  let choice: DisplayChoice
  let isChecked: Bool
}

enum PanelDisplay {
  static let menuTitle = "Show panel on"
  static let activeTitle = "Active display"
  static let mainTitle = "Main display"
  static let notConnectedSuffix = " (not connected)"
  static let forgetTitle = "Forget other setups"

  /// Picks the display for the panel.
  /// - active: display of the focused window, else the mouse display, else the main display.
  /// - main: the main display.
  /// - a chosen display: that display, else the main display.
  /// Last resort: the mouse display, then the first connected display.
  static func target(
    choice: DisplayChoice, connected: [DisplayID], main: DisplayID?, focused: DisplayID?,
    mouse: DisplayID?
  ) -> DisplayID? {
    let present = { (id: DisplayID?) in id.flatMap { connected.contains($0) ? $0 : nil } }
    let ordered: [DisplayID?]
    switch choice {
    case .active: ordered = [focused, mouse, main]
    case .main: ordered = [main, mouse]
    case .display(let id): ordered = [id, main, mouse]
    }
    return ordered.lazy.compactMap(present).first ?? connected.first
  }

  /// Menu entries: Active, Main, each connected display, and the chosen display
  /// when it is not connected (name from `lastName`).
  static func menuEntries(
    choice: DisplayChoice, lastName: String?, displays: [DisplayInfo]
  ) -> [DisplayMenuEntry] {
    var entries = [
      DisplayMenuEntry(title: activeTitle, choice: .active, isChecked: choice == .active),
      DisplayMenuEntry(title: mainTitle, choice: .main, isChecked: choice == .main),
    ]
    entries += displays.map {
      DisplayMenuEntry(
        title: $0.name, choice: .display($0.id), isChecked: choice == .display($0.id))
    }
    if case .display(let id) = choice, !displays.contains(where: { $0.id == id }) {
      entries.append(
        DisplayMenuEntry(
          title: (lastName ?? "Unknown display") + notConnectedSuffix, choice: choice,
          isChecked: true))
    }
    return entries
  }
}

/// Identifies a display setup: the sorted UUIDs of the connected displays.
/// Duplicates stay: two identical monitors can report the same UUID.
enum DisplaySetup {
  static func key(_ displays: [DisplayID]) -> String {
    displays.map(\.uuid).sorted().joined(separator: ",")
  }
}

/// The display choice of each display setup. Newest first, at most `limit` setups.
/// A setup with the default choice (`.active`) has no entry: it needs no memory.
struct DisplayChoiceMemory: Codable, Equatable, Sendable {
  struct Entry: Codable, Equatable, Sendable {
    let key: String
    let choice: String
    let name: String?
  }

  static let limit = 20
  private(set) var entries: [Entry] = []

  func choice(for key: String) -> DisplayChoice {
    DisplayChoice(stored: entries.first { $0.key == key }?.choice)
  }

  func name(for key: String) -> String? {
    entries.first { $0.key == key }?.name
  }

  func hasOtherSetups(than key: String) -> Bool { entries.contains { $0.key != key } }

  mutating func set(_ choice: DisplayChoice, name: String?, for key: String) {
    entries.removeAll { $0.key == key }
    guard choice != .active else { return }
    entries.insert(Entry(key: key, choice: choice.stored, name: name), at: 0)
    if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
  }

  mutating func forgetOthers(keeping key: String) {
    entries.removeAll { $0.key != key }
  }
}
