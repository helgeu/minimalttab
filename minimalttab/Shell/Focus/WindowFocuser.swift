import AppKit

@MainActor
protocol WindowFocusing {
  func focus(_ window: WindowInfo)
}

/// Brings one window to the front. Unhide and activate use `NSRunningApplication`
/// on the main thread. The AX steps run on the app's worker queue. An entry for an app
/// with no window gets the reopen event instead (`reopen`).
@MainActor
struct WindowFocuser: WindowFocusing {
  let worker: (Int32) -> AppWorker?

  func focus(_ window: WindowInfo) {
    let plan = focusPlan(for: window)
    let app = NSRunningApplication(processIdentifier: window.pid)
    if plan.contains(.unhideApp) { _ = app?.unhide() }
    if plan.contains(.reopenApp) {
      reopen(app)
      return
    }
    guard let worker = worker(window.pid) else {
      _ = app?.activate()
      return
    }
    worker.perform(plan.filter(\.usesAccessibility), onWindow: window.id) {
      DispatchQueue.main.async { MainActor.assumeIsolated { _ = app?.activate() } }
    }
  }

  /// Does what a click on the Dock icon does: it activates the app and sends the reopen event
  /// (`kAEReopenApplication`), so the app can open a window. `NSWorkspace.openApplication`
  /// is the public call that sends the event to an app that already runs. It needs the bundle
  /// URL; an app without one, or a failed call, gets a plain activate.
  private func reopen(_ app: NSRunningApplication?) {
    guard let url = app?.bundleURL else {
      _ = app?.activate()
      return
    }
    let configuration = NSWorkspace.OpenConfiguration()
    NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
      guard error != nil else { return }
      DispatchQueue.main.async { MainActor.assumeIsolated { _ = app?.activate() } }
    }
  }
}
