import AppKit
import ApplicationServices
import Foundation

/// The limits and counts of `panel-speed`. `--target-ms` only marks a miss; the other limits fail.
private struct PanelSpeedOptions {
  let expectFront: Int32
  let coldCount: Int
  let warmCount: Int
  let idleMs: Int
  let targetMs: Double
  let medianLimit: Double
  let p95Limit: Double
  let firstLimit: Double
  let timeoutMs = 2000

  init(_ args: [String]) {
    func option(_ name: String, _ fallback: Int) -> Int {
      optionValue(name, in: args).flatMap { Int($0) } ?? fallback
    }
    expectFront = Int32(option("--expect-front-pid", 0))
    coldCount = option("--cold", 5)
    warmCount = option("--warm", 20)
    idleMs = option("--idle-ms", 3000)
    targetMs = Double(option("--target-ms", 100))
    medianLimit = Double(option("--median-limit-ms", 130))
    p95Limit = Double(option("--p95-limit-ms", 250))
    firstLimit = Double(option("--first-limit-ms", 130))
  }
}

private struct PanelSpeedSamples {
  var cold: [Double] = []
  var warm: [Double] = []
  var misses = 0
}

private func formatMs(_ value: Double) -> String { String(format: "%.1f", value) }

private func panelSpeedStats(_ values: [Double]) -> [String: Any] {
  let sorted = values.sorted()
  guard !sorted.isEmpty else { return ["n": 0] }
  let mid = sorted.count / 2
  let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
  let p95 = sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)]
  return [
    "n": sorted.count, "min": formatMs(sorted[0]), "median": formatMs(median),
    "p95": formatMs(p95), "max": formatMs(sorted[sorted.count - 1]),
  ]
}

/// Key-to-panel time: posts the Tab key of Option+Tab and waits until a window of the app
/// `appPid` is on screen.
private final class PanelSpeedRun {
  let poster = KeyPoster()
  private let appPid: Int32
  private let options: PanelSpeedOptions
  private let optionDown: PlannedKeyEvent
  private let tab: [PlannedKeyEvent]

  init(appPid: Int32, options: PanelSpeedOptions, planned: [PlannedKeyEvent]) {
    self.appPid = appPid
    self.options = options
    optionDown = planned[0]
    tab = [planned[1], planned[2]]
  }

  private func panelVisible() -> Bool {
    onScreenWindowList().contains { window in
      (window[kCGWindowOwnerPID as String] as? Int) == Int(appPid) && isBigWindow(window)
    }
  }

  private func waitFor(visible: Bool, timeoutMs: Int) -> Bool {
    let start = DispatchTime.now().uptimeNanoseconds
    while panelVisible() != visible {
      if Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) > timeoutMs {
        return false
      }
      usleep(500)
    }
    return true
  }

  /// Waits until the fixture is in front; activates it again while it is not.
  private func settleFront() throws {
    let expectFront = options.expectFront
    var settled = false
    for _ in 0..<30 where !settled {
      settled = frontPid() == expectFront
      if !settled {
        NSRunningApplication(processIdentifier: expectFront)?.activate()
        usleep(100_000)
      }
    }
    guard settled else {
      let now = frontPid().map(String.init) ?? "none"
      throw Failure(message: "frontmost pid is \(now), not \(expectFront), after 3 s")
    }
  }

  /// One press. Returns the time in milliseconds, or nil when no panel showed.
  func press() throws -> Double? {
    let timeoutMs = options.timeoutMs
    guard waitFor(visible: false, timeoutMs: timeoutMs) else {
      throw Failure(message: "panel visible before the key press")
    }
    try settleFront()
    let inputBefore = inputCounts()
    let postedBefore = poster.postedKeyDowns
    try poster.post(optionDown)
    usleep(20_000)
    let started = DispatchTime.now().uptimeNanoseconds
    try poster.post(tab[0])
    let shown = waitFor(visible: true, timeoutMs: timeoutMs)
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
    let frontAfter = frontPid()
    try poster.post(tab[1])
    poster.releaseAll()
    // Own key-downs come from the poster counter (Tab here), so a change of the planned keys cannot shift the result.
    let foreign = InputCounts.foreign(
      baseline: inputBefore, now: inputCounts(),
      posted: InputCounts(keyDowns: poster.postedKeyDowns - postedBefore))
    if case .inconclusive(let reason) = judgeFailure(
      frontPid: frontAfter, allowedPids: [options.expectFront, appPid], foreign: foreign)
    {
      throw Inconclusive(reason: reason)
    }
    guard waitFor(visible: false, timeoutMs: timeoutMs) else {
      throw Failure(message: "panel did not close after the release")
    }
    return shown ? elapsed : nil
  }

  /// Runs the cold and the warm presses. An `Inconclusive` stop ends the run with that verdict.
  func collect() throws -> PanelSpeedSamples {
    var samples = PanelSpeedSamples()
    do {
      for _ in 0..<options.coldCount {
        usleep(UInt32(options.idleMs) * 1000)
        if let elapsed = try press() { samples.cold.append(elapsed) } else { samples.misses += 1 }
      }
      for _ in 0..<options.warmCount {
        usleep(300_000)
        if let elapsed = try press() { samples.warm.append(elapsed) } else { samples.misses += 1 }
      }
    } catch let stop as Inconclusive {
      poster.releaseAll()
      emit(["verdict": "INCONCLUSIVE", "reason": stop.reason])
      finish(0)
    }
    return samples
  }
}

private func panelSpeedFailures(
  _ samples: PanelSpeedSamples, options: PanelSpeedOptions, median: Double, warmP95: Double
) -> [String] {
  var failures: [String] = []
  if samples.misses > 0 {
    failures.append("\(samples.misses) press(es) showed no panel within \(options.timeoutMs) ms")
  }
  if median > options.medianLimit {
    failures.append(
      "median \(formatMs(median)) ms is above the \(Int(options.medianLimit)) ms limit")
  }
  if warmP95 > options.p95Limit {
    failures.append(
      "warm p95 \(formatMs(warmP95)) ms is above the \(Int(options.p95Limit)) ms limit")
  }
  if options.firstLimit > 0, let first = samples.cold.first, first > options.firstLimit {
    failures.append(
      "first press after idle \(formatMs(first)) ms is above the \(Int(options.firstLimit)) ms limit"
    )
  }
  return failures
}

private func emitPanelSpeedReport(_ samples: PanelSpeedSamples, options: PanelSpeedOptions) {
  let all = panelSpeedStats(samples.cold + samples.warm)
  let median = Double((all["median"] as? String) ?? "") ?? .infinity
  let warmStats = panelSpeedStats(samples.warm)
  let warmP95 = Double((warmStats["p95"] as? String) ?? "") ?? .infinity
  let failures = panelSpeedFailures(samples, options: options, median: median, warmP95: warmP95)
  emit([
    "cold": panelSpeedStats(samples.cold), "warm": warmStats, "all": all,
    "misses": samples.misses,
    "firstPressMs": samples.cold.first.map(formatMs) ?? "none",
    "coldSamples": samples.cold.map(formatMs).joined(separator: ","),
    "warmSamples": samples.warm.map(formatMs).joined(separator: ","),
    "targetMiss": median > options.targetMs,
    "limits": [
      "targetMs": options.targetMs, "medianMs": options.medianLimit,
      "warmP95Ms": options.p95Limit, "firstMs": options.firstLimit,
    ],
    "failures": failures.joined(separator: "; "),
    "verdict": failures.isEmpty ? "PASS" : "FAIL",
  ])
}

/// Key-to-panel time: from posting the Tab key of Option+Tab until a window of the app
/// `--pid` is on screen. `--expect-front-pid` is the fixture that must be in front.
/// Cold presses follow `--idle-ms` of idle time; warm presses follow each other after 300 ms.
func runPanelSpeed(_ args: [String]) throws {
  try requireTrusted()
  guard let appPid = requestedPid else {
    throw Failure(
      message:
        "usage: panel-speed --pid <app pid> --expect-front-pid <pid> [--cold N] [--warm N] "
        + "[--idle-ms N] [--median-limit-ms N] [--p95-limit-ms N] [--first-limit-ms N]")
  }
  let options = PanelSpeedOptions(args)
  // Events: Option down, Tab down, Tab up (with the Option flag set).
  let planned = try KeySpec.parse(["opt-down", "tab"]).mapError { Failure(message: $0.message) }
    .get()
  guard planned.count == 3 else { throw Failure(message: "need Option down, Tab down, Tab up") }
  let speedRun = PanelSpeedRun(appPid: appPid, options: options, planned: planned)
  let sources = installSignalHandlers(speedRun.poster)
  defer {
    for source in sources { source.cancel() }
  }
  emitPanelSpeedReport(try speedRun.collect(), options: options)
}
