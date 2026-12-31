#if DEBUG
  /// A fixed list of demo windows for clean README and release images.
  /// Debug builds only. Titles are generic. No row has a real process (pid 0).
  enum DemoWindows {
    /// Keep the flag as one verbatim literal. The Release strings check
    /// looks for this exact text in the binary.
    static let flag = "--demo-windows"

    static func isActive(_ arguments: [String]) -> Bool {
      arguments.contains(flag)
    }

    /// In MRU order: the first row is the front window.
    static let list: [WindowInfo] = [
      row(1, "Safari", "com.apple.Safari", "Apple Developer"),
      row(2, "Mail", "com.apple.mail", "Inbox"),
      row(3, "Notes", "com.apple.Notes", "Shopping list"),
      row(4, "Terminal", "com.apple.Terminal", "~ — zsh"),
      row(5, "Calendar", "com.apple.iCal", "Calendar"),
      row(6, "Finder", "com.apple.finder", "Downloads"),
    ]

    private static func row(_ id: UInt64, _ app: String, _ bundleID: String, _ title: String)
      -> WindowInfo
    {
      WindowInfo(
        id: id, windowID: nil, pid: 0, bundleID: bundleID, appName: app, title: title,
        isMinimized: false, isAppHidden: false, role: WindowRules.windowRole,
        subrole: WindowRules.standardSubrole)
    }
  }
#endif
