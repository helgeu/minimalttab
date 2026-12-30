/// What `HotkeyTap` tells its observer. The port carries plain values, so the tap
/// never sees the telemetry sink.
enum HotkeySignal: Equatable, Sendable {
  case created
  case failed
  case disabled(TapDisabledReason)
  case stopped
}

/// Decorators for the hotkey tap: its signal port and its effect callback.
enum HotkeyObserver {
  static func report(by sink: TelemetrySink) -> @MainActor (HotkeySignal) -> Void {
    { signal in
      switch signal {
      case .created: sink.event(.tapCreated)
      case .failed: sink.event(.tapFailed)
      case .disabled(let reason): sink.event(.tapDisabled(reason: reason))
      case .stopped: sink.event(.tapStopped)
      }
    }
  }

  /// Logs every effect as `hotkey.effect`. Begins the `switch` interval on `.show`. Ends it as cancelled on `.hide` or
  /// `.commit` while it is still open: the panel never showed.
  static func observed(
    trace: SwitchTrace, sink: TelemetrySink, forward: @escaping @MainActor (SwitcherEffect) -> Void
  ) -> @MainActor (SwitcherEffect) -> Void {
    { effect in
      sink.event(.hotkeyEffect(effect))
      switch effect {
      case .show: trace.begin()
      case .hide, .commit: trace.finish(.cancelled)
      case .select: break
      }
      forward(effect)
    }
  }
}
