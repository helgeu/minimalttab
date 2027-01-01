import Foundation

/// One counter series: a family and its label value (nil for a family with no label).
enum CounterKey: Hashable, Sendable {
  case tapDisabled(reason: String)
  case axReadFailed(code: String)
  case axSubscribeFailed(code: String)
  case axUnresponsive
  case panelShown
}

/// A pure summary of telemetry records. It reads only parsed `evt=` records and keeps
/// counts and durations. No field text other than `reason` and `code` enters it.
struct DiagnosticsSummary: Equatable, Sendable {
  var counts: [CounterKey: Int] = [:]
  /// `switch.end` with `outcome=shown`, in milliseconds order of arrival.
  var switchDurations: [Duration] = []
  var axReadDurations: [Duration] = []
  /// First and last record time. Nil for no records.
  var window: ClosedRange<Date>?

  static let unknownLabel = "unknown"

  static func fold(_ records: [TelemetryRecord]) -> DiagnosticsSummary {
    var summary = DiagnosticsSummary()
    for record in records {
      guard record.kind == .event else { continue }
      summary.extendWindow(record.date)
      switch record.name {
      case "tap.disabled":
        summary.bump(.tapDisabled(reason: record.fields["reason"] ?? unknownLabel))
      case "ax.read.failed":
        summary.bump(.axReadFailed(code: record.fields["code"] ?? unknownLabel))
      case "ax.subscribe.failed":
        summary.bump(.axSubscribeFailed(code: record.fields["code"] ?? unknownLabel))
      case "ax.unresponsive":
        summary.bump(.axUnresponsive)
      case "panel.shown":
        summary.bump(.panelShown)
      case "switch.end":
        if record.fields["outcome"] == "shown", let duration = milliseconds(record) {
          summary.switchDurations.append(duration)
        }
      case "ax.read":
        if let duration = milliseconds(record) { summary.axReadDurations.append(duration) }
      default:
        break
      }
    }
    return summary
  }

  private mutating func bump(_ key: CounterKey) { counts[key, default: 0] += 1 }

  private mutating func extendWindow(_ date: Date) {
    guard let current = window else {
      window = date...date
      return
    }
    window = min(current.lowerBound, date)...max(current.upperBound, date)
  }

  /// Nil when `ms` is missing, not a whole number, or negative.
  private static func milliseconds(_ record: TelemetryRecord) -> Duration? {
    guard let text = record.fields["ms"], let value = Int(text), value >= 0 else { return nil }
    return .milliseconds(value)
  }
}

/// Nearest-rank percentile of samples sorted ascending. Nil for no samples.
/// `fraction` below 0 or above 1 clamps to the first or last sample. NaN counts as 0.
func percentile(_ fraction: Double, of sorted: [Duration]) -> Duration? {
  guard !sorted.isEmpty else { return nil }
  let count = sorted.count
  let clamped = fraction.isNaN ? 0 : min(max(fraction, 0), 1)
  let rank = Int((clamped * Double(count) - 1e-9).rounded(.up))
  return sorted[min(max(rank, 1), count) - 1]
}
