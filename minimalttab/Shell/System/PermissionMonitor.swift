import AppKit
import ApplicationServices
import Foundation

extension PermissionPane {
  static var current: PermissionPane {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return PermissionPane(version: MacOSVersion(major: v.majorVersion, minor: v.minorVersion))
  }
}

@MainActor
final class PermissionMonitor {
  private static let privacyAndSecurityURL =
    "x-apple.systempreferences:com.apple.preference.security"

  // Tried in order. The first URL is the one that works on macOS 27.2.1.
  private static let settingsURLs = [
    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
    privacyAndSecurityURL,
  ]

  private var tracker: PermissionTracker
  var state: PermissionState { tracker.state }
  private var timer: Timer?
  private let onChange: @MainActor (PermissionState) -> Void
  private let onOpenFailed: @MainActor () -> Void

  init(
    onChange: @escaping @MainActor (PermissionState) -> Void,
    onOpenFailed: @escaping @MainActor () -> Void = {}
  ) {
    tracker = PermissionTracker(initial: PermissionState(isTrusted: AXIsProcessTrusted()))
    self.onChange = onChange
    self.onOpenFailed = onOpenFailed
  }

  func start() {
    if state == .notAllowed {
      // The string value of kAXTrustedCheckOptionPrompt. The C global is not concurrency-safe.
      let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    }
    updatePolling()
  }

  func openSettings() {
    let pane = PermissionPane.current
    // On 27.3 and later no known URL opens the list. Open Privacy & Security and explain.
    if pane.needsManualSteps {
      openPrivacyAndSecurityThenExplain(pane: pane)
      return
    }
    let opened = Self.settingsURLs.lazy
      .compactMap(URL.init(string:))
      .contains { NSWorkspace.shared.open($0) }
    if !opened { onOpenFailed() }
  }

  // The alert waits for the completion handler, so a System Settings that starts cold
  // cannot cover it. Settings opens first so the steps stay on screen next to it.
  private func openPrivacyAndSecurityThenExplain(pane: PermissionPane) {
    guard let url = URL(string: Self.privacyAndSecurityURL) else { return }
    NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      let failed = error != nil
      DispatchQueue.main.async {
        MainActor.assumeIsolated { if failed { self.onOpenFailed() } }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = Permission.manualStepsTitle(pane: pane)
        alert.informativeText = Permission.manualStepsText(pane: pane)
        alert.runModal()
      }
    }
  }

  /// Checks the permission now. Call it when the menu opens.
  func refresh() {
    guard let new = tracker.observe(isTrusted: AXIsProcessTrusted()) else { return }
    onChange(new)
    updatePolling()
  }

  // The poll runs for the whole life of the app, so a revoke shows up. The interval
  // changes with the state; the timer restarts when it changes.
  private func updatePolling() {
    timer?.invalidate()
    timer = nil
    guard Permission.shouldPoll(for: state) else { return }
    let interval = Permission.pollInterval(for: state)
    timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }
}
