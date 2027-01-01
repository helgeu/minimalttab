/// What the shell got for one element id of an app. `Element` is the AX element type; the
/// core never looks inside it.
enum HiddenProbe<Element> {
  /// The call gave no element for this id.
  case noElement
  /// The element is gone (`-25202`). The id counts as empty.
  case invalid
  /// The app is busy (`-25204`). The scan stops and the shell tries again later.
  case busy
  case read(HiddenRead<Element>)
}

/// The public reads of one element. Most element ids are child elements (buttons, groups):
/// they have a window number (the window of the parent) but not the role `AXWindow`.
struct HiddenRead<Element> {
  var element: Element
  var windowNumber: UInt32?
  var role: String?
  var subrole: String?
}

/// A window that the scan accepted: the system window number and the element id of the app.
struct HiddenFound<Element> {
  var number: UInt32
  var id: UInt64
  var element: Element
}

enum HiddenAcceptance {
  /// A token-only window has no history of a visible subrole, so the rule is strict: role
  /// `AXWindow`, subrole `AXStandardWindow` (no dialog, no unknown subrole, no missing
  /// subrole), and a window number that the system window list holds and that no public
  /// list has yet.
  static func accepts(role: String?, subrole: String?, windowNumber: UInt32?, wanted: Set<UInt32>)
    -> Bool
  {
    guard role == WindowRules.windowRole, subrole == WindowRules.standardSubrole,
      let windowNumber
    else { return false }
    return wanted.contains(windowNumber)
  }
}

/// Which element ids one scan reads, and when it stops.
struct HiddenScanPlan: Equatable {
  /// A first scan reads ids below this.
  static let firstCeiling: UInt64 = 2048
  /// A first scan stops after this many ids in a row that have no window number.
  static let firstQuietLimit = 256
  /// A later scan reads at most this many ids above its start.
  static let laterReach: UInt64 = 2048
  static let minimumQuietLimit = 64
  static let maximumQuietLimit = 512

  let startID: UInt64
  /// Exclusive end.
  let ceiling: UInt64
  /// Stop after this many ids in a row that have no window number.
  let quietLimit: Int
  /// A first scan counts quiet ids only after the first hit: the first ids of an app are empty.
  let countsFromFirstHit: Bool

  /// The first scan of an app reads from 0. Later scans start above the highest window id
  /// that an earlier scan saw. Their quiet limit follows the largest gap between ids that
  /// had a window number.
  init(state: HiddenPidState) {
    if let top = state.maxWindowID {
      startID = top + 1
      ceiling = top + 1 + Self.laterReach
      quietLimit = min(
        max(2 * state.maxGap + 16, Self.minimumQuietLimit), Self.maximumQuietLimit)
      countsFromFirstHit = false
    } else {
      startID = 0
      ceiling = Self.firstCeiling
      quietLimit = Self.firstQuietLimit
      countsFromFirstHit = true
    }
  }
}

enum HiddenScanEnd: Equatable {
  /// The quiet limit was reached.
  case quiet
  /// The last id of the plan was read.
  case ceiling
  /// Every wanted window was found.
  case allFound
  /// A busy app stopped the scan. Nothing is concluded from it.
  case busy

  /// True when the scan read far enough to say that a wanted window that it did not find
  /// has no element (a ghost).
  var isComplete: Bool { self == .quiet || self == .ceiling }
}

/// Steps through the element ids of one scan. The shell asks `nextID`, builds the element,
/// and calls `consume` with what it got. A loop over these two calls can stop at any time
/// and go on later, so a long scan can share its queue with other work.
struct HiddenScanCursor<Element> {
  private let plan: HiddenScanPlan
  private let wanted: Set<UInt32>
  private var quiet = 0
  private var counting: Bool
  private var lastHit: UInt64?
  private(set) var nextID: UInt64?
  private(set) var found: [HiddenFound<Element>] = []
  private(set) var maxGap: Int
  private(set) var maxWindowID: UInt64?
  private(set) var end: HiddenScanEnd?
  private(set) var idsRead = 0

  init(state: HiddenPidState, wanted: Set<UInt32>) {
    plan = HiddenScanPlan(state: state)
    self.wanted = wanted
    counting = !plan.countsFromFirstHit
    lastHit = state.maxWindowID
    maxGap = state.maxGap
    maxWindowID = state.maxWindowID
    nextID = wanted.isEmpty ? nil : plan.startID
    end = wanted.isEmpty ? .allFound : nil
  }

  mutating func consume(_ probe: HiddenProbe<Element>) {
    guard let id = nextID else { return }
    idsRead += 1
    var hit = false
    switch probe {
    case .busy:
      finish(.busy)
      return
    case .noElement, .invalid:
      break
    case .read(let read):
      hit = absorb(read, id: id)
    }
    track(hit: hit, id: id)
    advance(from: id)
  }

  /// Records a read that has a window number. Returns whether the read was a hit.
  private mutating func absorb(_ read: HiddenRead<Element>, id: UInt64) -> Bool {
    guard let number = read.windowNumber else { return false }
    if read.role == WindowRules.windowRole { maxWindowID = max(maxWindowID ?? id, id) }
    if HiddenAcceptance.accepts(
      role: read.role, subrole: read.subrole, windowNumber: number, wanted: wanted),
      !found.contains(where: { $0.number == number })
    {
      found.append(HiddenFound(number: number, id: id, element: read.element))
    }
    return true
  }

  private mutating func track(hit: Bool, id: UInt64) {
    if hit {
      if let lastHit { maxGap = max(maxGap, Int(id - lastHit)) }
      lastHit = id
      quiet = 0
      counting = true
    } else if counting {
      quiet += 1
    }
  }

  private mutating func advance(from id: UInt64) {
    if wanted.isSubset(of: Set(found.map(\.number))) {
      finish(.allFound)
    } else if quiet >= plan.quietLimit {
      finish(.quiet)
    } else if id + 1 >= plan.ceiling {
      finish(.ceiling)
    } else {
      nextID = id + 1
    }
  }

  private mutating func finish(_ reason: HiddenScanEnd) {
    end = reason
    nextID = nil
  }
}
