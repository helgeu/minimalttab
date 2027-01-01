import AppKit

/// Keeps the row icons. A first read of an icon through LaunchServices takes about 3 ms, so 15 rows
/// took 40 to 55 ms on the main thread (mtt-zp3.53.7). The cache fills on a utility queue at start
/// and on each app launch, so `icon(for:)` is a lookup when the panel opens.
final class PanelIconCache: @unchecked Sendable {
  private let lock = NSLock()
  private var cache = LookupCache<PanelIconSource, NSImage>()
  private let queue = DispatchQueue(label: "minimalttab.panel-icons", qos: .utility)
  private var observers: [NSObjectProtocol] = []

  init() {
    let center = NSWorkspace.shared.notificationCenter
    observers.append(
      center.addObserver(
        forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil
      ) {
        [weak self] note in
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        self?.warm(pid: app.processIdentifier)
      })
    observers.append(
      center.addObserver(
        forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil
      ) {
        [weak self] note in
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        self?.evict(pid: app.processIdentifier)
      })
    let running = NSWorkspace.shared.runningApplications
      .filter { $0.activationPolicy == .regular }.map(\.processIdentifier)
    for pid in running { warm(pid: pid) }
  }

  deinit {
    for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
  }

  /// The icon of a row: the first source that gives one. The last source is the symbol;
  /// an empty image is the answer when even that fails.
  func icon(for row: PanelRow) -> NSImage {
    for source in PanelIconSource.sources(pid: row.pid, bundleID: row.bundleID) {
      if let image = image(for: source) { return image }
    }
    return NSImage()
  }

  private func warm(pid: Int32) {
    queue.async { [self] in _ = image(for: .runningApp(pid: pid)) }
  }

  private func evict(pid: Int32) {
    lock.lock()
    defer { lock.unlock() }
    cache.remove(.runningApp(pid: pid))
  }

  private func image(for source: PanelIconSource) -> NSImage? {
    lock.lock()
    let known = cache.value(for: source)
    let generation = cache.generation(for: source)
    lock.unlock()
    if let known { return known }
    guard let made = Self.make(source) else { return nil }
    lock.lock()
    cache.store(made, for: source, ifGeneration: generation)
    lock.unlock()
    return made
  }

  private static func make(_ source: PanelIconSource) -> NSImage? {
    switch source {
    case .runningApp(let pid):
      return NSRunningApplication(processIdentifier: pid)?.icon
    case .bundleID(let id):
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
        return nil
      }
      return NSWorkspace.shared.icon(forFile: url.path)
    case .symbol:
      return NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
    }
  }
}
