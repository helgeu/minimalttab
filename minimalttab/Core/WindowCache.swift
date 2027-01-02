struct AppRecord: Equatable, Sendable {
  let pid: Int32
  var bundleID: String?
  var appName: String
  var isHidden: Bool
}

struct WindowCache: Equatable, Sendable {
  var apps: [Int32: AppRecord] = [:]
  var windows: [WindowInfo] = []
  var mru = MRUList()
  /// Pids of the known apps, most recently activated first. It orders the apps that have
  /// no window in the panel list.
  var appOrder: [Int32] = []

  /// Windows, most recently used first.
  var orderedWindows: [WindowInfo] {
    let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return mru.order.compactMap { byID[$0] }
  }
  /// Subrole of each window id from the last time it was visible. It also holds
  /// windows that the rules drop, such as a real dialog.
  var visibleSubroles: [UInt64: VisibleSubrole] = [:]
  /// True after the start-up seed ran.
  var isSeeded = false
  /// Windows the user focused before the seed ran, most recent first.
  var focusedBeforeSeed: [UInt64] = []
}

enum WindowChange: Equatable, Sendable {
  case appLaunched(AppRecord)
  case appTerminated(pid: Int32)
  case windowsReplaced(pid: Int32, [WindowInfo])
  case appHidden(pid: Int32)
  case appUnhidden(pid: Int32)
  case windowFocused(pid: Int32, id: UInt64)
  case appActivated(pid: Int32)
  case seeded(frontToBack: [UInt32])
}

/// Pure reducer. It ignores changes for apps that are not in the cache, so a
/// late result for a terminated app has no effect. It keeps only switchable
/// windows. A focus change moves a known window to the front of the MRU list. A
/// focus change for an unknown window has no effect. App fields (name, bundle ID, hidden)
/// always come from the app record.
func apply(_ cache: WindowCache, _ change: WindowChange) -> WindowCache {
  switch change {
  case .appLaunched(let record):
    var next = cache
    next.apps[record.pid] = record
    if !cache.appOrder.contains(record.pid) { next.appOrder.append(record.pid) }
    next.windows = cache.windows.map { $0.pid == record.pid ? stamp($0, record) : $0 }
    return next

  case .appTerminated(let pid):
    var next = cache
    next.apps[pid] = nil
    next.appOrder = cache.appOrder.filter { $0 != pid }
    next.windows = cache.windows.filter { $0.pid != pid }
    next.visibleSubroles = cache.visibleSubroles.filter { $0.value.pid != pid }
    next.mru = cache.mru.reconciled(with: next.windows.map(\.id))
    return next

  case .windowsReplaced(let pid, let infos):
    return replacingWindows(cache, pid: pid, infos)

  case .appHidden(let pid):
    return settingHidden(cache, pid: pid, true)

  case .appUnhidden(let pid):
    return settingHidden(cache, pid: pid, false)

  case .windowFocused(let pid, let id):
    return focusing(cache, pid: pid, id: id)

  case .appActivated(let pid):
    guard cache.apps[pid] != nil else { return cache }
    var next = cache
    next.appOrder = [pid] + cache.appOrder.filter { $0 != pid }
    return next

  case .seeded(let frontToBack):
    return seeding(cache, frontToBack: frontToBack)
  }
}

private func replacingWindows(_ cache: WindowCache, pid: Int32, _ infos: [WindowInfo])
  -> WindowCache
{
  guard let record = cache.apps[pid] else { return cache }
  let stamped = infos.filter { $0.pid == pid }.map { stamp($0, record) }
  let liveIDs = Set(stamped.map(\.id))
  var memory = cache.visibleSubroles.filter { $0.value.pid != pid || liveIDs.contains($0.key) }
  for window in stamped where !window.isMinimized && !window.isAppHidden {
    memory[window.id] = VisibleSubrole(pid: pid, subrole: window.subrole)
  }
  var next = cache
  next.visibleSubroles = memory
  next.windows =
    cache.windows.filter { $0.pid != pid }
    + stamped.filter { WindowRules.isSwitchable($0, visibleSubrole: memory[$0.id]) }
  next.mru = cache.mru.reconciled(with: next.windows.map(\.id))
  return next
}

private func focusing(_ cache: WindowCache, pid: Int32, id: UInt64) -> WindowCache {
  guard cache.windows.contains(where: { $0.id == id && $0.pid == pid }) else { return cache }
  var next = cache
  next.mru = cache.mru.touching(id)
  if !cache.isSeeded {
    next.focusedBeforeSeed = MRUList(order: [id] + cache.focusedBeforeSeed).order
  }
  return next
}

private func seeding(_ cache: WindowCache, frontToBack: [UInt32]) -> WindowCache {
  guard !cache.isSeeded else { return cache }
  var next = cache
  next.mru = StartupOrder.seeded(
    cache.mru, windows: cache.windows, frontToBack: frontToBack,
    focusedBefore: cache.focusedBeforeSeed)
  next.isSeeded = true
  next.focusedBeforeSeed = []
  return next
}

private func stamp(_ window: WindowInfo, _ record: AppRecord) -> WindowInfo {
  var copy = window
  copy.bundleID = record.bundleID
  copy.appName = record.appName
  copy.isAppHidden = record.isHidden
  return copy
}

private func settingHidden(_ cache: WindowCache, pid: Int32, _ hidden: Bool) -> WindowCache {
  guard var record = cache.apps[pid] else { return cache }
  record.isHidden = hidden
  var next = cache
  next.apps[pid] = record
  next.windows = cache.windows.map { $0.pid == pid ? stamp($0, record) : $0 }
  return next
}
