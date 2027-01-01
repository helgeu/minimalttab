/// A window with no role is not switchable, so a failed role read drops the window
/// from the cache. A busy app can fail one read (-25204) although the window is fine.
/// The worker keeps the last good role of each window and holds back a new window
/// with no known role, so a busy app never costs the cache a window (mtt-zp3.77).
struct WindowRoleRead: Equatable, Sendable {
  var info: WindowInfo
  /// `AXError.rawValue` of the role read; 0 is success.
  var roleCode: Int32
  /// `AXError.rawValue` of the title, minimized and subrole reads; 0 is success.
  var titleCode: Int32 = 0
  var minimizedCode: Int32 = 0
  var subroleCode: Int32 = 0
}

/// The last good title, minimized and subrole values of one window (mtt-zp3.140).
struct KeptAttributes: Equatable, Sendable {
  var title: String
  var isMinimized: Bool
  var subrole: String?
}

/// The attributes whose failed read the worker logs.
enum WindowAttribute: String, CaseIterable, Sendable {
  case title
  case minimized
  case subrole
}

struct AttributeFailure: Equatable, Sendable {
  let windowID: UInt64
  let attribute: WindowAttribute
  let code: Int32
}

struct RoleFailure: Equatable, Sendable {
  let windowID: UInt64
  let code: Int32
}

struct RoleResolution: Equatable, Sendable {
  /// Windows to deliver. A window with a failed role read carries its last good role.
  var windows: [WindowInfo]
  /// New windows with a failed role read and no known role. They are not delivered.
  var heldBack: [UInt64]
  /// Last good role of each window that is still in the list.
  var roles: [UInt64: String]
  /// Last good title, minimized and subrole values of each window that is still in the list.
  var attributes: [UInt64: KeptAttributes] = [:]
  /// Every transient role failure of this read, for the logs.
  var failures: [RoleFailure]

  /// Windows whose title, minimized or subrole read failed with a transient error.
  var attributeFailed: [UInt64] = []

  /// Every transient title, minimized or subrole failure of this read, for the logs.
  var attributeFailures: [AttributeFailure] = []

  /// True when the worker must read the list again: a held-back window needs a role,
  /// or a window shows a kept title, minimized or subrole value that may be stale.
  var needsRetry: Bool { !heldBack.isEmpty || !attributeFailed.isEmpty }
}

enum WindowReadRetry {
  static func isTransient(code: Int32) -> Bool {
    SubscriptionRetry.retryable.contains(code)
  }

  /// Pure. A good read replaces the role. A transient failure keeps the old role, or
  /// holds the window back when it has none. Another error is final: the window goes
  /// on as read. A window that left the list is not in `roles` any more.
  static func resolve(
    reads: [WindowRoleRead], lastKnown: [UInt64: String],
    lastAttributes: [UInt64: KeptAttributes] = [:]
  ) -> RoleResolution {
    var result = RoleResolution(windows: [], heldBack: [], roles: [:], failures: [])
    for read in reads {
      var info = read.info
      let id = info.id
      let attributeFailures = transientAttributeFailures(read, id: id)
      if !attributeFailures.isEmpty { result.attributeFailed.append(id) }
      result.attributeFailures += attributeFailures
      keepAttributes(&info, read, last: lastAttributes[id])
      result.attributes[id] = KeptAttributes(
        title: info.title, isMinimized: info.isMinimized, subrole: info.subrole)
      guard isTransient(code: read.roleCode) else {
        if let role = info.role { result.roles[id] = role }
        result.windows.append(info)
        continue
      }
      result.failures.append(RoleFailure(windowID: id, code: read.roleCode))
      guard let role = lastKnown[id] else {
        result.heldBack.append(id)
        continue
      }
      info.role = role
      result.roles[id] = role
      result.windows.append(info)
    }
    return result
  }

  private static func transientAttributeFailures(
    _ read: WindowRoleRead, id: UInt64
  ) -> [AttributeFailure] {
    let codes: [(WindowAttribute, Int32)] = [
      (.title, read.titleCode), (.minimized, read.minimizedCode), (.subrole, read.subroleCode),
    ]
    return codes.filter { isTransient(code: $0.1) }.map {
      AttributeFailure(windowID: id, attribute: $0.0, code: $0.1)
    }
  }

  /// A transient failure of the title, minimized or subrole read keeps the last good
  /// value. A window with no known value shows the value that was read.
  private static func keepAttributes(
    _ info: inout WindowInfo, _ read: WindowRoleRead, last: KeptAttributes?
  ) {
    guard let last else { return }
    if isTransient(code: read.titleCode) { info.title = last.title }
    if isTransient(code: read.minimizedCode) { info.isMinimized = last.isMinimized }
    if isTransient(code: read.subroleCode) { info.subrole = last.subrole }
  }
}
