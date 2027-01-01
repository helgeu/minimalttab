import Foundation

/// Writes a `DiagnosticsSummary` as OpenMetrics text. The text ends with `# EOF`.
enum OpenMetrics {
  static func render(_ summary: DiagnosticsSummary) -> String {
    var lines: [String] = []
    appendSummary(
      "minimalttab_switch_panel_seconds", summary.switchDurations, to: &lines)
    appendSummary("minimalttab_ax_read_seconds", summary.axReadDurations, to: &lines)
    appendCounter(
      "minimalttab_event_tap_disabled", label: "reason", summary: summary, to: &lines
    ) { if case .tapDisabled(let value) = $0 { value } else { nil } }
    appendCounter(
      "minimalttab_ax_read_failures", label: "code", summary: summary, to: &lines
    ) { if case .axReadFailed(let value) = $0 { value } else { nil } }
    appendCounter(
      "minimalttab_ax_subscribe_failures", label: "code", summary: summary, to: &lines
    ) { if case .axSubscribeFailed(let value) = $0 { value } else { nil } }
    appendCounter("minimalttab_ax_unresponsive", count: summary.counts[.axUnresponsive], to: &lines)
    appendCounter("minimalttab_panel_shown", count: summary.counts[.panelShown], to: &lines)
    lines.append("# EOF")
    return lines.joined(separator: "\n") + "\n"
  }

  private static func appendSummary(
    _ family: String, _ samples: [Duration], to lines: inout [String]
  ) {
    lines.append("# TYPE \(family) summary")
    lines.append("# UNIT \(family) seconds")
    let sorted = samples.sorted()
    for (label, fraction) in [("0.5", 0.5), ("0.95", 0.95)] {
      if let value = percentile(fraction, of: sorted) {
        lines.append("\(family){quantile=\"\(label)\"} \(seconds(value))")
      }
    }
    lines.append("\(family)_count \(sorted.count)")
    lines.append("\(family)_sum \(seconds(sorted.reduce(.zero, +)))")
  }

  private static func appendCounter(
    _ family: String, label: String, summary: DiagnosticsSummary, to lines: inout [String],
    value: (CounterKey) -> String?
  ) {
    lines.append("# TYPE \(family) counter")
    let series = summary.counts.compactMap { key, count in value(key).map { ($0, count) } }
    for (labelValue, count) in series.sorted(by: { $0.0 < $1.0 }) {
      lines.append("\(family)_total{\(label)=\"\(escape(labelValue))\"} \(count)")
    }
  }

  private static func appendCounter(_ family: String, count: Int?, to lines: inout [String]) {
    lines.append("# TYPE \(family) counter")
    lines.append("\(family)_total \(count ?? 0)")
  }

  private static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\n", with: "\\n")
  }

  /// Seconds with no trailing zeros, from whole milliseconds: `41 ms` prints `0.041`.
  private static func seconds(_ duration: Duration) -> String {
    let parts = duration.components
    let millis = Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    let whole = millis / 1000
    let fraction = millis % 1000
    guard fraction != 0 else { return "\(whole)" }
    var digits = String(format: "%03d", fraction)
    while digits.hasSuffix("0") { digits.removeLast() }
    return "\(whole).\(digits)"
  }
}
