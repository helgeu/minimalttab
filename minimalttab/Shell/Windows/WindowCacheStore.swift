import AppKit
import os

/// Owns the window cache. Observes app launch, quit, hide, and show. Starts one
/// `AppWorker` per regular app. Applies every result with the pure `apply`.
@MainActor
final class WindowCacheStore {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "windows")

  private(set) var cache = WindowCache()
  /// Center of the focused window in global display coordinates. Nil: no focused window.
  private(set) var focusedWindowCenter: CGPoint?
  private var workers: [Int32: AppWorker] = [:]
  private var tokens: [NSObjectProtocol] = []
  private var started = false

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
        $0.workers[$1.processIdentifier]?.requestFocusRead()
      },
    ]
    NSWorkspace.shared.runningApplications.forEach(register)
    Self.log.notice("window cache started")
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

  func worker(for pid: Int32) -> AppWorker? { workers[pid] }

  private func register(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    guard app.activationPolicy == .regular, pid != getpid(), workers[pid] == nil else { return }
    let name = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
    dispatch(
      .appLaunched(
        AppRecord(pid: pid, bundleID: app.bundleIdentifier, appName: name, isHidden: app.isHidden)))
    let worker = AppWorker(
      pid: pid,
      deliver: { [weak self] pid, windows in
        DispatchQueue.main.async {
          MainActor.assumeIsolated { self?.dispatch(.windowsReplaced(pid: pid, windows)) }
        }
      },
      deliverFocus: { [weak self] pid, id, center in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            guard let self else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            self.focusedWindowCenter = center
            if let id { self.dispatch(.windowFocused(pid: pid, id: id)) }
          }
        }
      })
    workers[pid] = worker
    worker.start()
  }

  private func unregister(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    workers.removeValue(forKey: pid)?.stop()
    dispatch(.appTerminated(pid: pid))
  }

  private func dispatch(_ change: WindowChange) {
    let before = cache
    cache = apply(cache, change)
    guard cache != before else { return }
    switch change {
    case .windowsReplaced(let pid, _):
      let name = cache.apps[pid]?.appName ?? "?"
      let count = cache.windows.filter { $0.pid == pid }.count
      Self.log.info(
        "app \(name, privacy: .public): \(count) windows, total \(self.cache.windows.count)")
    case .appLaunched(let record):
      Self.log.info("app launched: \(record.appName, privacy: .public)")
    case .appTerminated(let pid):
      Self.log.info("app terminated: pid \(pid), total \(self.cache.windows.count)")
    case .windowFocused(let pid, let id):
      Self.log.debug("focus: pid \(pid) window \(id)")
    default:
      Self.log.debug("change applied, total \(self.cache.windows.count)")
    }
  }
}
