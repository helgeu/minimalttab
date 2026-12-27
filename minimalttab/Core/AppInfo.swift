enum AppInfo {
  static func versionString(from info: [String: Any]?) -> String {
    (info?["CFBundleShortVersionString"] as? String).map { "v\($0)" } ?? "unknown"
  }
}
