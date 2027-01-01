import Foundation

extension DiagnosticsFacts {
  /// The header facts of the running app. `launched` is the start time of the process.
  static func live(
    launched: Date, accessibilityAllowed: Bool, eventTapActive: Bool, now: Date = Date()
  ) -> DiagnosticsFacts {
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let info = Bundle.main.infoDictionary
    return DiagnosticsFacts(
      version: AppInfo.version(from: info), build: AppInfo.build(from: info),
      macOS: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
      uptimeSeconds: max(0, Int(now.timeIntervalSince(launched))),
      accessibilityAllowed: accessibilityAllowed,
      eventTap: eventTapActive ? "active" : "inactive")
  }
}
