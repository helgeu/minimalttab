/// Pure: what the window cache holds, for the `cache.snapshot` event.
enum CacheSnapshot {
  /// `runningRegular`: pids of running apps with activation policy `.regular`.
  /// `untracked`: those with no cache entry or no cached window.
  static func event(cache: WindowCache, runningRegular: [Int32]) -> TelemetryEvent {
    var counts: [Int32: Int] = [:]
    for window in cache.windows { counts[window.pid, default: 0] += 1 }
    let perApp = counts.keys.sorted().map { PidCount(pid: Pid($0), count: Count(counts[$0] ?? 0)) }
    let untracked = Set(runningRegular).filter { counts[$0] == nil }.sorted().map(Pid.init)
    return .cacheSnapshot(
      total: Count(cache.windows.count), apps: Count(cache.apps.count), perApp: perApp,
      untracked: untracked)
  }
}
