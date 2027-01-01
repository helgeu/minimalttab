/// Holds the open `switch` interval. The composition root owns one instance and
/// gives it to the hotkey and panel decorators. All users run on the main actor.
/// Ending the interval also writes `evt=switch.end`: `OSLogStore` returns no
/// signposts, so Copy Diagnostics reads the duration from that line.
@MainActor
final class SwitchTrace {
  private let sink: TelemetrySink
  private let now: () -> ContinuousClock.Instant
  private var started: ContinuousClock.Instant?
  private(set) var current: IntervalHandle?

  init(sink: TelemetrySink, now: @escaping () -> ContinuousClock.Instant = { .now }) {
    self.sink = sink
    self.now = now
  }

  /// Starts a `switch` interval. An interval that is still open ends as superseded.
  func begin() {
    finish(.superseded)
    started = now()
    current = sink.interval(.switch)
  }

  /// Ends the open interval, if any.
  func finish(_ outcome: SwitchOutcome) {
    guard let handle = current else { return }
    let elapsed = started.map { $0.duration(to: now()) } ?? .zero
    handle.end(outcome)
    sink.event(.switchEnd(outcome: outcome, duration: Milliseconds(elapsed: elapsed)))
    current = nil
    started = nil
  }
}
