/// The port the window cache store reports to. `observed(by:)` is its decorator.
@MainActor
struct WindowCacheObserver {
  var started: (_ apps: Int) -> Void
  var launched: (RunningAppRecord) -> Void
  var terminated: (_ pid: Int32, _ total: Int) -> Void
  var workerReport: (RunningAppRecord) -> AppWorkerReport
  var changed: (_ total: Int) -> Void = { _ in }
  var focused: (_ pid: Int32) -> Void = { _ in }
  var spaceChanged: (_ apps: Int) -> Void = { _ in }
  var hiddenScan: (_ pids: Int, _ windows: Int, _ milliseconds: Int) -> Void = { _, _, _ in }
  var seeded: (_ onScreen: Int, _ numbers: WindowNumberSupport) -> Void = { _, _ in }

  static let silent = WindowCacheObserver(
    started: { _ in }, launched: { _ in }, terminated: { _, _ in }, workerReport: { _ in { _ in } })

  func observed(by sink: TelemetrySink) -> WindowCacheObserver {
    WindowCacheObserver(
      started: {
        sink.event(.cacheStarted(apps: Count($0)))
        started($0)
      },
      launched: {
        sink.event(.appLaunched(pid: Pid($0.pid), app: AppName($0)))
        launched($0)
      },
      terminated: {
        sink.event(.appTerminated(pid: Pid($0), total: Count($1)))
        terminated($0, $1)
      },
      workerReport: { app in
        let inner = workerReport(app)
        let recording = AppWorkerObserver.observed(by: sink, app: app)
        return { signal in
          recording(signal)
          inner(signal)
        }
      },
      changed: {
        sink.event(.cacheChange(total: Count($0)))
        changed($0)
      },
      focused: {
        sink.event(.focusObserved(pid: Pid($0)))
        focused($0)
      },
      spaceChanged: {
        sink.event(.spaceChanged(apps: Count($0)))
        spaceChanged($0)
      },
      hiddenScan: {
        sink.event(.hiddenScan(pids: Count($0), windows: Count($1), duration: Milliseconds($2)))
        hiddenScan($0, $1, $2)
      },
      seeded: {
        sink.event(.cacheSeeded(onScreen: Count($0), numbers: $1))
        seeded($0, $1)
      })
  }
}
