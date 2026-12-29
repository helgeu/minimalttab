import AppKit
import os

@MainActor
protocol WindowFocusing {
  func focus(_ window: WindowInfo)
}

/// Brings one window to the front. Unhide and activate use `NSRunningApplication`
/// on the main thread. The AX steps run on the app's worker queue.
@MainActor
struct WindowFocuser: WindowFocusing {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "focus")

  let worker: (Int32) -> AppWorker?

  func focus(_ window: WindowInfo) {
    let plan = focusPlan(for: window)
    let app = NSRunningApplication(processIdentifier: window.pid)
    Self.log.notice("focus pid=\(window.pid) steps=\(plan.count)")
    if plan.contains(.unhideApp) { _ = app?.unhide() }
    guard let worker = worker(window.pid) else {
      _ = app?.activate()
      return
    }
    worker.perform(plan.filter(\.usesAccessibility), onWindow: window.id) {
      DispatchQueue.main.async { MainActor.assumeIsolated { _ = app?.activate() } }
    }
  }
}
