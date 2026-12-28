struct AppRecord: Equatable, Sendable {
  let pid: Int32
  var bundleID: String?
  var appName: String
  var isHidden: Bool
}

struct WindowCache: Equatable, Sendable {
  var apps: [Int32: AppRecord] = [:]
  var windows: [WindowInfo] = []
}

enum WindowChange: Equatable, Sendable {
  case appLaunched(AppRecord)
  case appTerminated(pid: Int32)
  case windowsReplaced(pid: Int32, [WindowInfo])
  case appHidden(pid: Int32)
  case appUnhidden(pid: Int32)
}

/// Pure reducer. It ignores changes for apps that are not in the cache, so a
/// late result for a terminated app has no effect. It keeps only switchable
/// windows. App fields (name, bundle ID, hidden) always come from the app record.
func apply(_ cache: WindowCache, _ change: WindowChange) -> WindowCache {
  switch change {
  case .appLaunched(let record):
    var next = cache
    next.apps[record.pid] = record
    next.windows = cache.windows.map { $0.pid == record.pid ? stamp($0, record) : $0 }
    return next

  case .appTerminated(let pid):
    var next = cache
    next.apps[pid] = nil
    next.windows = cache.windows.filter { $0.pid != pid }
    return next

  case .windowsReplaced(let pid, let infos):
    guard let record = cache.apps[pid] else { return cache }
    var next = cache
    next.windows =
      cache.windows.filter { $0.pid != pid }
      + infos.filter { $0.pid == pid }.map { stamp($0, record) }.filter(WindowRules.isSwitchable)
    return next

  case .appHidden(let pid):
    return settingHidden(cache, pid: pid, true)

  case .appUnhidden(let pid):
    return settingHidden(cache, pid: pid, false)
  }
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
