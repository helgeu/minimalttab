struct KeyModifiers: OptionSet, Sendable {
  let rawValue: Int

  static let option = KeyModifiers(rawValue: 1 << 0)
  static let shift = KeyModifiers(rawValue: 1 << 1)
  static let command = KeyModifiers(rawValue: 1 << 2)
  static let control = KeyModifiers(rawValue: 1 << 3)
}

enum SwitcherState: Equatable, Sendable {
  case idle
  case active(step: Int)

  var isActive: Bool {
    if case .active = self { return true }
    return false
  }
}

enum SwitcherEvent: Equatable, Sendable {
  case tab(shift: Bool)
  case optionReleased
  case reset
}

enum SwitcherEffect: Equatable, Sendable {
  case show(step: Int)
  case select(step: Int)
  case commit(step: Int)
  case hide
}

/// `step` counts Tab presses from the start position. The reducer does not know the window count.
func reduce(_ state: SwitcherState, _ event: SwitcherEvent) -> (SwitcherState, [SwitcherEffect]) {
  switch (state, event) {
  case (.idle, .tab(let shift)):
    let step = shift ? -1 : 1
    return (.active(step: step), [.show(step: step)])
  case (.active(let current), .tab(let shift)):
    let step = current + (shift ? -1 : 1)
    return (.active(step: step), [.select(step: step)])
  case (.active(let current), .optionReleased):
    return (.idle, [.commit(step: current), .hide])
  case (.active, .reset):
    return (.idle, [.hide])
  case (.idle, .optionReleased), (.idle, .reset):
    return (.idle, [])
  }
}

enum Hotkey {
  static let tabKeyCode: Int64 = 48

  /// Swallow Tab (down, up, repeat) only when Option is held and Command and Control are not.
  static func shouldSwallow(keyCode: Int64, modifiers: KeyModifiers) -> Bool {
    keyCode == tabKeyCode
      && modifiers.contains(.option)
      && modifiers.isDisjoint(with: [.command, .control])
  }

  static func isOptionRelease(modifiers: KeyModifiers, state: SwitcherState) -> Bool {
    state.isActive && !modifiers.contains(.option)
  }

  /// Maps a step to a window index. The result wraps in both directions.
  static func index(forStep step: Int, count: Int) -> Int? {
    guard count > 0 else { return nil }
    return ((step % count) + count) % count
  }
}
