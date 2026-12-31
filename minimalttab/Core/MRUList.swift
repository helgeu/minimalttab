/// Window ids, most recent first. Pure value type.
/// Start-up seeding (mtt-zp3.5) builds a list with `init(order:)`.
struct MRUList: Equatable, Sendable {
  private(set) var order: [UInt64]

  init(order: [UInt64] = []) {
    var seen = Set<UInt64>()
    self.order = order.filter { seen.insert($0).inserted }
  }

  /// Moves the id to the front. Adds it when it is new.
  func touching(_ id: UInt64) -> MRUList {
    MRUList(order: [id] + order)
  }

  func removing(_ id: UInt64) -> MRUList {
    MRUList(order: order.filter { $0 != id })
  }

  /// Drops ids that are not in `ids`. Appends new ids at the back, in the given
  /// order. A new window has no use history, so it ranks below known windows
  /// (PLAN.md decision "Never-focused windows"). Known windows keep their order.
  func reconciled(with ids: [UInt64]) -> MRUList {
    let live = Set(ids)
    return MRUList(order: order.filter(live.contains) + ids)
  }
}
