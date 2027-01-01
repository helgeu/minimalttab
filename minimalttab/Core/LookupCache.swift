/// A plain key-to-value store for values that are slow to make and stay valid
/// until the key is removed (for example the icon of a running app).
///
/// A value is made outside the store, so a remove can happen while it is being made.
/// Read `generation(for:)` before you make the value and store it with `ifGeneration:`:
/// a remove in between raises the generation, and the late value is dropped.
struct LookupCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
  private var values: [Key: Value] = [:]
  private var generations: [Key: Int] = [:]

  var count: Int { values.count }

  func value(for key: Key) -> Value? { values[key] }

  func generation(for key: Key) -> Int { generations[key] ?? 0 }

  mutating func store(_ value: Value, for key: Key) { values[key] = value }

  /// Stores the value only when no remove of this key ran since `generation`. Returns whether it stored.
  @discardableResult
  mutating func store(_ value: Value, for key: Key, ifGeneration generation: Int) -> Bool {
    guard generations[key] ?? 0 == generation else { return false }
    values[key] = value
    return true
  }

  mutating func remove(_ key: Key) {
    values[key] = nil
    generations[key] = (generations[key] ?? 0) + 1
  }
}
