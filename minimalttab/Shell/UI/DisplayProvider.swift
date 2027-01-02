import AppKit

/// Reads the connected displays from AppKit and CoreGraphics. No AX calls.
@MainActor
enum DisplayProvider {
  static func id(of screen: NSScreen) -> DisplayID? {
    guard
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return nil }
    return id(of: CGDirectDisplayID(number.uint32Value))
  }

  static func id(of display: CGDirectDisplayID) -> DisplayID? {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue(),
      let text = CFUUIDCreateString(nil, uuid) as String?
    else { return nil }
    return DisplayID(uuid: text)
  }

  static var connected: [DisplayInfo] {
    NSScreen.screens.compactMap { screen in
      id(of: screen).map { DisplayInfo(id: $0, name: screen.localizedName) }
    }
  }

  /// The display with the menu bar. `NSScreen.main` is the focused screen, not this one.
  static var mainID: DisplayID? { NSScreen.screens.first.flatMap(id(of:)) }

  static var mouseID: DisplayID? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }.flatMap(id(of:))
  }

  static func displayID(at point: CGPoint?) -> DisplayID? {
    guard let point else { return nil }
    var display: CGDirectDisplayID = 0
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else {
      return nil
    }
    return id(of: display)
  }

  static func screen(for id: DisplayID) -> NSScreen? {
    NSScreen.screens.first { Self.id(of: $0) == id }
  }
}

/// Stores the display choice per display setup in UserDefaults (JSON).
struct PanelDisplaySetting {
  private static let memoryKey = "panelDisplayChoices"
  let defaults: UserDefaults

  var memory: DisplayChoiceMemory {
    get {
      defaults.data(forKey: Self.memoryKey)
        .flatMap { try? JSONDecoder().decode(DisplayChoiceMemory.self, from: $0) }
        ?? DisplayChoiceMemory()
    }
    nonmutating set {
      defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.memoryKey)
    }
  }

  func choice(for key: String) -> DisplayChoice { memory.choice(for: key) }

  func lastName(for key: String) -> String? { memory.name(for: key) }

  func set(_ choice: DisplayChoice, name: String?, for key: String) {
    var current = memory
    current.set(choice, name: name, for: key)
    memory = current
  }

  func forgetOthers(keeping key: String) {
    var current = memory
    current.forgetOthers(keeping: key)
    memory = current
  }
}

/// Stores the "Show apps without windows" choice in UserDefaults. It is off until the user
/// turns it on. A launch argument `-showAppsWithoutWindows YES` overrides it for one run
/// (the e2e scenario uses this).
struct AppsWithoutWindowsSetting {
  static let key = "showAppsWithoutWindows"
  let defaults: UserDefaults

  var isOn: Bool {
    get { defaults.bool(forKey: Self.key) }
    nonmutating set { defaults.set(newValue, forKey: Self.key) }
  }
}
