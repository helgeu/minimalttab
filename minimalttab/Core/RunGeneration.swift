/// Tells a timer or a worker result whether it still belongs to the current run.
/// Each `begin` starts a new run. `invalidate` ends the current run. A timer or
/// result that captured an older generation must do nothing when it arrives.
struct RunGeneration: Equatable {
  private(set) var generation = 0

  mutating func begin() -> Int {
    generation += 1
    return generation
  }

  mutating func invalidate() {
    generation += 1
  }

  func isCurrent(_ captured: Int) -> Bool {
    captured == generation
  }
}
