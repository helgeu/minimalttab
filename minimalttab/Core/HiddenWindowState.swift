/// One row of the system window list (`CGWindowListCopyWindowInfo`), as plain values.
struct SystemWindowRow: Equatable, Sendable {
  var number: UInt32
  var pid: Int32
  var layer: Int
  var width: Double
  var height: Double
}

enum HiddenWindowDemand {
  /// Rows smaller than this on a side are helper windows and slivers.
  static let minimumSide = 100.0

  /// The window numbers per app that could be real windows: layer 0, at least 100x100.
  static func candidates(in rows: [SystemWindowRow]) -> [Int32: Set<UInt32>] {
    rows.reduce(into: [:]) { result, row in
      guard row.layer == 0, row.width >= minimumSide, row.height >= minimumSide else { return }
      result[row.pid, default: []].insert(row.number)
    }
  }
}

/// What the scans learned about one app. Element ids rise with creation order, so a later
/// scan needs to read only ids above the highest window id.
struct HiddenPidState: Equatable, Sendable {
  /// Window number to element id, for windows that only the private call gave.
  private(set) var windows: [UInt32: UInt64] = [:]
  /// The highest id with role `AXWindow` that a scan saw. Nil before the first scan found one.
  private(set) var maxWindowID: UInt64?
  /// The largest distance between two ids that had a window number.
  private(set) var maxGap = 0
  /// Window numbers of the system list that a complete scan found no element for.
  private(set) var ghosts: Set<UInt32> = []

  /// Window numbers to look for: in the system list, in no public list yet, and not
  /// mapped or ruled out by an earlier scan.
  func wanted(present: Set<UInt32>, published: Set<UInt32>) -> Set<UInt32> {
    present.subtracting(published).subtracting(windows.keys).subtracting(ghosts)
  }

  /// Forgets windows and ghosts that the system list no longer has.
  func pruned(present: Set<UInt32>) -> HiddenPidState {
    var next = self
    next.windows = windows.filter { present.contains($0.key) }
    next.ghosts = ghosts.intersection(present)
    return next
  }

  /// Forgets windows that the worker dropped (invalid element, destroyed). A later scan can
  /// find them again when the system list still has them.
  func removing(numbers: [UInt32]) -> HiddenPidState {
    var next = self
    for number in numbers { next.windows[number] = nil }
    return next
  }

  /// A Space change or an app start may give a ghost an element. Look again.
  func clearingGhosts() -> HiddenPidState {
    var next = self
    next.ghosts = []
    return next
  }

  /// The state after a scan. A busy stop keeps the windows it found and concludes nothing else.
  func finishing<Element>(_ cursor: HiddenScanCursor<Element>, wanted: Set<UInt32>)
    -> HiddenPidState
  {
    var next = self
    for window in cursor.found { next.windows[window.number] = window.id }
    next.maxWindowID = cursor.maxWindowID
    next.maxGap = cursor.maxGap
    if cursor.end?.isComplete == true {
      next.ghosts.formUnion(wanted.subtracting(cursor.found.map(\.number)))
    }
    return next
  }
}

/// What one app reports after a scan request.
struct HiddenScanSummary: Equatable, Sendable {
  /// False when the app had nothing to look for, or the private call is missing.
  var scanned: Bool
  var windows: Int

  static let skipped = HiddenScanSummary(scanned: false, windows: 0)
}

/// Counts the answers of one pass over several apps. The pass logs one line when all
/// apps have answered, and only when at least one app scanned.
struct HiddenScanTally: Equatable {
  private(set) var waiting: Int
  private(set) var scanned = 0
  private(set) var windows = 0

  init(waiting: Int) { self.waiting = waiting }

  var isDone: Bool { waiting <= 0 }

  mutating func record(_ summary: HiddenScanSummary) {
    waiting -= 1
    guard summary.scanned else { return }
    scanned += 1
    windows += summary.windows
  }
}
