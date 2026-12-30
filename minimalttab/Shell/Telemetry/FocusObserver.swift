/// Decorator for `WindowFocusing`. It records the plan size, then focuses.
@MainActor
struct ObservedFocuser: WindowFocusing {
  let inner: WindowFocusing
  let sink: TelemetrySink

  func focus(_ window: WindowInfo) {
    sink.event(.focus(pid: Pid(window.pid), steps: Count(focusPlan(for: window).count)))
    inner.focus(window)
  }
}
