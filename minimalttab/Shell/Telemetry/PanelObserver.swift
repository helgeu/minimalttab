import AppKit

/// Decorator for the panel-shown callback of `SwitcherController`. On each panel
/// open it records the cache content (`cache.snapshot`) and then `panel.shown`.
/// A hint, `cache.gap`, follows from a utility queue (mtt-zp3.154).
enum PanelObserver {
  static func observed(
    by sink: TelemetrySink, cache: @escaping () -> WindowCache,
    runningRegular: @escaping () -> [Int32],
    windowServerCounts: @escaping @Sendable () -> [Int32: Int] = { [:] }
  ) -> (_ listed: Int, _ step: Int, _ visible: Int) -> Void {
    { listed, step, visible in
      let current = cache()
      sink.event(CacheSnapshot.event(cache: current, runningRegular: runningRegular()))
      sink.event(
        .panelShown(
          raw: Count(current.windows.count), listed: Count(listed), step: step,
          visible: Count(visible)))
      // The window-server read runs off the main thread, after `panel.shown`, so it
      // cannot slow the panel. `current` is a value copy; `sink.event` is thread-safe.
      DispatchQueue.global(qos: .utility).async {
        if let gap = CacheSnapshot.gapEvent(
          cache: current, windowServerCounts: windowServerCounts())
        {
          sink.event(gap)
        }
      }
    }
  }
}

/// Decorator for the panel. The `render` interval covers `show`. When `show`
/// returns, the panel is visible: the `switch` interval ends as shown.
@MainActor
struct ObservedPanel: SwitcherPresenting {
  let inner: SwitcherPresenting
  let sink: TelemetrySink
  let trace: SwitchTrace

  func show(_ model: PanelModel, on screen: NSScreen?) {
    let render = sink.interval(.render)
    inner.show(model, on: screen)
    render.end()
    trace.finish(.shown)
  }

  func update(_ model: PanelModel) { inner.update(model) }
  func hide() { inner.hide() }
}

extension PanelObserver {
  /// Decorator for the window list read: the `list` interval covers the call.
  static func timed(
    by sink: TelemetrySink, _ windows: @escaping () -> [WindowInfo]
  ) -> () -> [WindowInfo] {
    {
      let list = sink.interval(.list)
      defer { list.end() }
      return windows()
    }
  }
}
