/// A plain key-to-value store for values that are slow to make and stay valid
/// until the key is removed (for example the icon of a running app).
struct LookupCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
  private var values: [Key: Value] = [:]

  var count: Int { values.count }

  func value(for key: Key) -> Value? { values[key] }

  mutating func store(_ value: Value, for key: Key) { values[key] = value }

  mutating func remove(_ key: Key) { values[key] = nil }
}
