/// Holds the open `switch` interval. The composition root owns one instance and
/// gives it to the hotkey and panel decorators. All users run on the main actor.
@MainActor
final class SwitchTrace {
  private let sink: TelemetrySink
  private(set) var current: IntervalHandle?

  init(sink: TelemetrySink) {
    self.sink = sink
  }

  /// Starts a `switch` interval. An interval that is still open ends as superseded.
  func begin() {
    finish(.superseded)
    current = sink.interval(.switch)
  }

  /// Ends the open interval, if any.
  func finish(_ outcome: SwitchOutcome) {
    current?.end(outcome)
    current = nil
  }
}
