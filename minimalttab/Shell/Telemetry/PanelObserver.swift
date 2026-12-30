/// Decorator for the panel-shown callback of `SwitcherController`. On each panel
/// open it records the cache content (`cache.snapshot`) and then `panel.shown`.
enum PanelObserver {
  static func observed(
    by sink: TelemetrySink, cache: @escaping () -> WindowCache,
    runningRegular: @escaping () -> [Int32]
  ) -> (_ listed: Int, _ step: Int, _ visible: Int) -> Void {
    { listed, step, visible in
      let current = cache()
      sink.event(CacheSnapshot.event(cache: current, runningRegular: runningRegular()))
      sink.event(
        .panelShown(
          raw: Count(current.windows.count), listed: Count(listed), step: step,
          visible: Count(visible)))
    }
  }
}
