import AppKit

/// Owns the window cache. Observes app launch, quit, hide, and show. Starts one
/// `AppWorker` per regular app. Applies every result with the pure `apply`.
@MainActor
final class WindowCacheStore {
  private let observer: WindowCacheObserver
  private(set) var cache = WindowCache()
  /// Center of the focused window in global display coordinates. Nil: no focused window.
  private(set) var focusedWindowCenter: CGPoint?
  private var workers: [Int32: AppWorker] = [:]
  private var tokens: [NSObjectProtocol] = []
  private var started = false
  private var awaitingFirstRead: Set<Int32> = []
  private var seeded = false
  private var runGeneration = RunGeneration()
  private static let runGenerationSeconds: TimeInterval = 3

  init(observer: WindowCacheObserver = .silent) {
    self.observer = observer
  }

  /// Safe to call many times. Call it only when the permission is allowed.
  func start() {
    guard !started else { return }
    started = true
    let center = NSWorkspace.shared.notificationCenter
    tokens = [
      observe(center, NSWorkspace.didLaunchApplicationNotification) { $0.register($1) },
      observe(center, NSWorkspace.didTerminateApplicationNotification) { $0.unregister($1) },
      observe(center, NSWorkspace.didHideApplicationNotification) {
        $0.dispatch(.appHidden(pid: $1.processIdentifier))
      },
      observe(center, NSWorkspace.didUnhideApplicationNotification) {
        $0.dispatch(.appUnhidden(pid: $1.processIdentifier))
      },
      observe(center, NSWorkspace.didActivateApplicationNotification) {
        $0.appActivated(pid: $1.processIdentifier)
      },
    ]
    tokens.append(
      center.addObserver(
        forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.spaceChanged() }
      })
    let run = runGeneration.begin()
    NSWorkspace.shared.runningApplications.forEach(register)
    observer.started(workers.count)
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.runGenerationSeconds) { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.runGeneration.isCurrent(run) else { return }
        self.seed()
      }
    }
    seedWhenReady()
  }

  /// Stops every worker and forgets the cache. Call it when the permission is revoked.
  /// `start` builds the cache again after a new grant.
  func stop() {
    guard started else { return }
    started = false
    runGeneration.invalidate()
    for token in tokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    tokens = []
    for worker in workers.values { worker.stop() }
    workers = [:]
    cache = WindowCache()
    focusedWindowCenter = nil
    awaitingFirstRead = []
    seeded = false
  }

  private func observe(
    _ center: NotificationCenter, _ name: Notification.Name,
    _ handler: @escaping @MainActor (WindowCacheStore, NSRunningApplication) -> Void
  ) -> NSObjectProtocol {
    center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      else { return }
      MainActor.assumeIsolated {
        guard let self else { return }
        handler(self, app)
      }
    }
  }

  /// The activated app may show windows of another Space. Read its list again, then its focus.
  /// `requestRefresh` waits 100 ms and merges calls, so quick switches give one read per app.
  private func appActivated(pid: Int32) {
    guard let worker = workers[pid] else { return }
    worker.requestRefresh()
    worker.requestFocusRead()
  }

  /// A Space switch changes which windows the AX list shows. Read every app again.
  private func spaceChanged() {
    observer.spaceChanged(workers.count)
    for worker in workers.values { worker.requestRefresh() }
  }

  func worker(for pid: Int32) -> AppWorker? { workers[pid] }

  private func register(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    guard app.activationPolicy == .regular, pid != getpid(), workers[pid] == nil else { return }
    let name = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
    let record = RunningAppRecord(pid: pid, displayName: name)
    observer.launched(record)
    if !seeded { awaitingFirstRead.insert(pid) }
    dispatch(
      .appLaunched(
        AppRecord(pid: pid, bundleID: app.bundleIdentifier, appName: name, isHidden: app.isHidden)))
    let run = runGeneration.generation
    let worker = AppWorker(
      pid: pid,
      deliver: { [weak self] pid, windows in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            self?.deliverWindows(run: run, pid: pid, windows: windows)
          }
        }
      },
      deliverFocus: { [weak self] pid, id, center in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            self?.deliverFocus(run: run, pid: pid, id: id, center: center)
          }
        }
      },
      report: observer.workerReport(record))
    workers[pid] = worker
    worker.start()
  }

  /// The run of the current start. A worker stamps its results with it.
  var currentRun: Int { runGeneration.generation }

  /// A window list from a worker of an older run does nothing.
  func deliverWindows(run: Int, pid: Int32, windows: [WindowInfo]) {
    guard runGeneration.isCurrent(run) else { return }
    dispatch(.windowsReplaced(pid: pid, windows))
  }

  /// A focus result from a worker of an older run, or of a non-frontmost app, does nothing.
  func deliverFocus(run: Int, pid: Int32, id: UInt64?, center: CGPoint?) {
    guard runGeneration.isCurrent(run) else { return }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
    applyFocus(pid: pid, id: id, center: center)
  }

  private func unregister(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    workers.removeValue(forKey: pid)?.stop()
    dispatch(.appTerminated(pid: pid))
    observer.terminated(pid, cache.windows.count)
  }

  /// Seeds the MRU order once, when every app that ran at start has delivered its
  /// first window list. A hung app does not block: `seed` also runs after a deadline.
  private func seedWhenReady() {
    if !seeded, awaitingFirstRead.isEmpty { seed() }
  }

  private func seed() {
    guard !seeded else { return }
    seeded = true
    awaitingFirstRead = []
    let order = WindowStackOrder.onScreenFrontToBack()
    observer.seeded(order.count, WindowNumber.isAvailable ? .available : .missing)
    dispatch(.seeded(frontToBack: order))
  }

  /// A focus result that arrives after `stop` does nothing.
  func applyFocus(pid: Int32, id: UInt64?, center: CGPoint?) {
    guard started else { return }
    focusedWindowCenter = center
    if let id {
      observer.focused(pid)
      dispatch(.windowFocused(pid: pid, id: id))
    }
  }

  /// A result that arrives after `stop` does nothing. It must not seed a stopped store.
  func dispatch(_ change: WindowChange) {
    guard started else { return }
    switch change {
    case .windowsReplaced(let pid, _), .appTerminated(let pid):
      awaitingFirstRead.remove(pid)
    default: break
    }
    let before = cache
    cache = apply(cache, change)
    if cache != before { observer.changed(cache.windows.count) }
    seedWhenReady()
  }
}
