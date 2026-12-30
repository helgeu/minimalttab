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

  /// `windowServerCounts`: layer 0 windows per pid that CoreGraphics lists, on any Space.
  /// Returns nil when no app has more of them than the cache. A gap is a hint, not proof:
  /// browser pop-ups are CG windows too. It shows apps whose Accessibility window list
  /// leaves out windows of other Spaces (mtt-zp3.154) or of a full-screen Space (mtt-zp3.121).
  static func gapEvent(cache: WindowCache, windowServerCounts: [Int32: Int]) -> TelemetryEvent? {
    var cached: [Int32: Int] = [:]
    for window in cache.windows { cached[window.pid, default: 0] += 1 }
    let gaps = windowServerCounts.keys.sorted().compactMap { pid -> PidGap? in
      let server = windowServerCounts[pid] ?? 0
      guard cache.apps[pid] != nil, server > (cached[pid] ?? 0) else { return nil }
      return PidGap(pid: Pid(pid), windowServer: Count(server), cached: Count(cached[pid] ?? 0))
    }
    return gaps.isEmpty ? nil : .cacheGap(gaps: gaps)
  }
}
