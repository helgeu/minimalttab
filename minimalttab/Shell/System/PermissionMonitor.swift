import AppKit
import ApplicationServices
import Foundation
import os

extension PermissionPane {
  static var current: PermissionPane {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return PermissionPane(version: MacOSVersion(major: v.majorVersion, minor: v.minorVersion))
  }
}

@MainActor
final class PermissionMonitor {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "permission")

  private static let privacyAndSecurityURL =
    "x-apple.systempreferences:com.apple.preference.security"

  // Tried in order. The first URL is the one that works on macOS 27.2.1.
  private static let settingsURLs = [
    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
    privacyAndSecurityURL,
  ]

  private(set) var state: PermissionState
  private var timer: Timer?
  private let onChange: @MainActor (PermissionState) -> Void

  init(onChange: @escaping @MainActor (PermissionState) -> Void) {
    state = PermissionState(isTrusted: AXIsProcessTrusted())
    self.onChange = onChange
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
    if !opened { Self.log.error("could not open settings") }
  }

  // The alert waits for the completion handler, so a System Settings that starts cold
  // cannot cover it. Settings opens first so the steps stay on screen next to it.
  private func openPrivacyAndSecurityThenExplain(pane: PermissionPane) {
    guard let url = URL(string: Self.privacyAndSecurityURL) else { return }
    NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      if let error { Self.log.error("could not open settings: \(error.localizedDescription)") }
      DispatchQueue.main.async {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = Permission.manualStepsTitle(pane: pane)
        alert.informativeText = Permission.manualStepsText(pane: pane)
        alert.runModal()
      }
    }
  }

  private func refresh() {
    let new = PermissionState(isTrusted: AXIsProcessTrusted())
    guard new != state else { return }
    state = new
    Self.log.notice("permission changed: allowed=\(new == .allowed)")
    onChange(new)
    updatePolling()
  }

  // Polling stops when allowed. It does not restart if the permission is
  // removed later. A restart of the app shows the new state.
  private func updatePolling() {
    if Permission.shouldPoll(for: state) {
      guard timer == nil else { return }
      timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.refresh() }
      }
    } else {
      timer?.invalidate()
      timer = nil
    }
  }
}
