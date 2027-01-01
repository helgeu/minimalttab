import Foundation

/// Plain facts about the running app for the report header.
struct DiagnosticsFacts: Equatable, Sendable {
  var version: String
  var build: String
  var macOS: String
  var uptimeSeconds: Int
  var accessibilityAllowed: Bool
  var eventTap: String
}

/// Builds the Copy Diagnostics text. It is pure: the shell reads the log and passes the lines in.
/// Only log lines in the `evt=` format with known field names and safe values reach the text.
/// Each field name has a value shape (`DiagnosticsValueShape`). A value that does not fit the
/// shape of its name becomes `<redacted>`. The report has no app names and no window titles: the
/// key `app` is not allowed, so a line drops it (owner, 2027-01-01). The report is meant for a
/// public issue.
enum DiagnosticsReport {
  static let maxLines = 2000
  static let maxBytes = 256 * 1024
  static let maxValueLength = 64
  static let redacted = "<redacted>"

  /// The header value of `event_tap`: the only two words the app writes.
  static let eventTapShape = DiagnosticsValueShape.word(["active", "inactive"])

  /// Field names of the event catalogue that carry numbers, lists or fixed words. A field with
  /// another name (an app name, a title) is dropped.
  static let allowedKeys: Set<String> = [
    "version", "build", "macos", "apps", "total", "per_app", "untracked", "gaps", "pid",
    "windows", "ms", "code", "attempt", "window", "attr", "count", "notification", "raw",
    "listed",
    "step", "visible", "pids", "on_screen", "numbers", "reason", "kind", "outcome", "steps",
    "allowed", "subscribed",
  ]

  /// `lines` are log messages, oldest first. The text has the header, the metrics, and the
  /// newest lines that fit in `maxLines` and `maxBytes`, after one `truncated=<n>` line when
  /// older lines were cut.
  static func render(
    facts: DiagnosticsFacts, summary: DiagnosticsSummary, lines: [String],
    maxLines: Int = DiagnosticsReport.maxLines, maxBytes: Int = DiagnosticsReport.maxBytes
  ) -> String {
    let head = header(facts) + "\n\n" + OpenMetrics.render(summary) + "\n"
    let kept = lines.compactMap { sanitize($0) }
    let markerReserve = "truncated=\(kept.count)\n".utf8.count
    var budget = maxBytes - head.utf8.count - markerReserve
    var chosen: [String] = []
    for line in kept.reversed() {
      let cost = line.utf8.count + 1
      guard chosen.count < maxLines, cost <= budget else { break }
      budget -= cost
      chosen.append(line)
    }
    let cut = kept.count - chosen.count
    var text = head
    if cut > 0 { text += "truncated=\(cut)\n" }
    text += chosen.reversed().map { $0 + "\n" }.joined()
    return capped(text, to: maxBytes)
  }

  /// The longest prefix of `text` that is at most `limit` bytes, cut at a character edge.
  private static func capped(_ text: String, to limit: Int) -> String {
    guard text.utf8.count > limit else { return text }
    var result = ""
    var used = 0
    for character in text {
      used += String(character).utf8.count
      if used > limit { break }
      result.append(character)
    }
    return result
  }

  /// Nil for a line that is not a telemetry line. A field that is allowed but has no shape in
  /// `shapes` gets `<redacted>`.
  static func sanitize(
    _ line: String, allowedKeys: Set<String> = DiagnosticsReport.allowedKeys,
    shapes: [String: DiagnosticsValueShape] = DiagnosticsValueShape.byKey
  ) -> String? {
    guard let record = TelemetryRecord.parse(message: line),
      TelemetryEvent.names.contains(record.name)
    else { return nil }
    let parts = line.split(separator: " ", omittingEmptySubsequences: true)
    var out = [String(parts[0])]
    for part in parts.dropFirst() {
      guard let separator = part.firstIndex(of: "=") else { return nil }
      let key = String(part[..<separator])
      guard allowedKeys.contains(key) else { continue }
      let value = String(part[part.index(after: separator)...])
      out.append("\(key)=\(shapes[key].map { safe(value, $0) } ?? redacted)")
    }
    return out.joined(separator: " ")
  }

  private static func header(_ facts: DiagnosticsFacts) -> String {
    [
      "MinimAltTab diagnostics",
      "version=\(safe(facts.version, .version)) build=\(safe(facts.build, .version))"
        + " macos=\(safe(facts.macOS, .version))",
      "uptime_s=\(facts.uptimeSeconds)",
      "accessibility=\(facts.accessibilityAllowed ? "allowed" : "denied")",
      "event_tap=\(safe(facts.eventTap, eventTapShape))",
    ].joined(separator: "\n")
  }

  /// Checks the whole value, then cuts it to `maxValueLength`.
  private static func safe(_ value: String, _ shape: DiagnosticsValueShape) -> String {
    shape.accepts(value) ? String(value.prefix(maxValueLength)) : redacted
  }
}
