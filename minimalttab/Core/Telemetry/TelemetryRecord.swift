import Foundation

struct TelemetryRecord: Equatable, Sendable {
  enum Kind: Equatable, Sendable { case event, intervalBegin, intervalEnd }

  let date: Date
  /// The first part of the event name, for example `ax` for `ax.read`.
  let category: String
  let kind: Kind
  let name: String
  let fields: [String: String]

  /// Reads one line made by `TelemetryEvent.message`. Returns nil for any other text.
  static func parse(
    message: String, date: Date = .distantPast, kind: Kind = .event
  ) -> TelemetryRecord? {
    let parts = message.split(separator: " ", omittingEmptySubsequences: true)
    guard let head = parts.first, head.hasPrefix("evt=") else { return nil }
    let name = String(head.dropFirst(4))
    guard !name.isEmpty else { return nil }
    var fields: [String: String] = [:]
    for part in parts.dropFirst() {
      guard let separator = part.firstIndex(of: "=") else { return nil }
      fields[String(part[..<separator])] = String(part[part.index(after: separator)...])
    }
    return TelemetryRecord(
      date: date, category: category(ofName: name), kind: kind, name: name, fields: fields)
  }

  /// The part before the first dot: `ax` for `ax.read`.
  static func category(ofName name: String) -> String {
    name.split(separator: ".").first.map(String.init) ?? name
  }
}
