/// Which windows a refresh must still probe after the app returned a window list.
/// An app can omit windows that are on another Space, for example while a full-screen
/// Space is active. A window that the worker saw earlier, or that a created notification
/// carried, stays a candidate. `OffSpaceKeep` then decides whether it stays.
enum SpaceRefresh {
  /// Window ids that the new list omits: known ones first, then created ones that are not
  /// known yet. Each id appears once. Input order is kept.
  static func omitted(listed: [UInt64], known: [UInt64], created: [UInt64]) -> [UInt64] {
    var seen = Set(listed)
    return (known + created).filter { seen.insert($0).inserted }
  }

  /// `items` with `item` added at the end, unless `same` already matches an item.
  /// A worker uses it so two created notifications for one window give one element.
  static func appendingDistinct<T>(
    _ item: T, to items: [T], same: (T, T) -> Bool
  ) -> [T] {
    items.contains { same($0, item) } ? items : items + [item]
  }
}
