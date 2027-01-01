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

/// System events that can leave the panel open without a commit.
/// Sources (Apple docs, NSWorkspace notifications): `sessionDidResignActiveNotification`
/// (user switch), `screensDidSleepNotification` (display sleep, which the screen
/// lock follows when a lock-on-sleep setting is on) and `willSleepNotification`
/// always close the panel. `sessionDidBecomeActiveNotification` and
/// `screensDidWakeNotification` close it when Option is no longer held: a plain lock
/// (no display sleep) hides the Option release from the key listener.
enum SystemInterruption: CaseIterable, Sendable {
  case sessionResigned
  case screensSleep
  case systemSleep
  case sessionBecameActive
  case screensWake

  /// The event to apply, or nil when the system event changes nothing.
  func event(optionHeld: Bool) -> SwitcherEvent? {
    switch self {
    case .sessionResigned, .screensSleep, .systemSleep: return .reset
    case .sessionBecameActive, .screensWake: return optionHeld ? nil : .reset
    }
  }
}

enum Hotkey {
  static let tabKeyCode: Int64 = 48
  static let escapeKeyCode: Int64 = 53

  /// Swallow a Tab key-down (and repeat) only when Option is held and Command and Control are not.
  static func shouldSwallow(keyCode: Int64, modifiers: KeyModifiers) -> Bool {
    keyCode == tabKeyCode
      && modifiers.contains(.option)
      && modifiers.isDisjoint(with: [.command, .control])
  }

  static func isOptionRelease(modifiers: KeyModifiers, state: SwitcherState) -> Bool {
    state.isActive && !modifiers.contains(.option)
  }

  enum InputKind: Sendable { case keyDown, keyUp, flagsChanged }

  struct Input: Sendable {
    let kind: InputKind
    let keyCode: Int64
    let modifiers: KeyModifiers
    /// True for an auto-repeat key-down (the key is still held from an earlier key-down).
    var isRepeat = false
  }

  struct Decision: Equatable, Sendable {
    let swallow: Bool
    let events: [SwitcherEvent]
    let swallowedTabDown: Bool
    var swallowedEscDown = false
    var passedEscDown = false
    /// Key codes (not Tab, not Escape) whose key-down was swallowed and whose key-up is still due.
    var swallowedKeys: Set<Int64> = []
  }

  /// Decides what to do with one key event. Rules, in order:
  /// 1. Active and Command or Control held: reset (no commit). The event passes through.
  /// 2. Active and Option not held: commit (the Option release was missed or just happened).
  /// 3. Tab key-up is swallowed if and only if its key-down was swallowed.
  /// 4. Tab key-down is swallowed by `shouldSwallow` and opens or advances the session.
  /// 5. Escape key-down with the panel open and Option held cancels (reset, no commit) and is
  ///    swallowed. Its repeats and its key-up are swallowed too. Escape passes through otherwise.
  /// 6. An Escape key-down that passed through (for example Escape held before Option+Tab) marks
  ///    the press as passed. Its repeats never cancel and pass through, up to its key-up.
  ///    A new (non-repeat) Escape key-down drops the mark, so a lost key-up cannot make the
  ///    next Escape pass through.
  /// 7. Any other key-down with the panel open, Option held, and no Command or Control is
  ///    swallowed, so no key reaches the app behind the panel (Option+F would type "ƒ").
  ///    The key code goes in `swallowedKeys`. Its repeats are swallowed, also when Option is
  ///    released first, and its key-up is swallowed too.
  /// 8. A repeat of a key pressed before the panel opened is not in `swallowedKeys`. It passes
  ///    through, and so does its key-up. A new (non-repeat) key-down that the panel does not
  ///    own passes through and drops a stale entry of that key.
  static func decide(
    state: SwitcherState, swallowedTabDown: Bool, swallowedEscDown: Bool = false,
    passedEscDown: Bool = false, swallowedKeys: Set<Int64> = [], input: Input
  ) -> Decision {
    let marks = KeyMarks(
      swallowedTabDown: swallowedTabDown, swallowedEscDown: swallowedEscDown,
      passedEscDown: passedEscDown, swallowedKeys: swallowedKeys)
    var decision = decideKey(state: state, marks: marks, input: input)
    if input.keyCode != escapeKeyCode { decision.passedEscDown = passedEscDown }
    if input.keyCode == escapeKeyCode || input.keyCode == tabKeyCode {
      decision.swallowedKeys = swallowedKeys
    }
    return decision
  }

  /// The keys that the decider swallowed or passed earlier, as it gets them from the last decision.
  private struct KeyMarks {
    let swallowedTabDown: Bool
    let swallowedEscDown: Bool
    let passedEscDown: Bool
    let swallowedKeys: Set<Int64>
  }

  private static func decideKey(
    state: SwitcherState, marks: KeyMarks, input: Input
  ) -> Decision {
    let guardEvents: [SwitcherEvent]
    if state.isActive && !input.modifiers.isDisjoint(with: [.command, .control]) {
      guardEvents = [.reset]
    } else if isOptionRelease(modifiers: input.modifiers, state: state) {
      guardEvents = [.optionReleased]
    } else {
      guardEvents = []
    }
    if input.keyCode == escapeKeyCode {
      return decideEscape(state: state, marks: marks, guardEvents: guardEvents, input: input)
    }
    guard input.keyCode == tabKeyCode else {
      return decideOther(state: state, marks: marks, guardEvents: guardEvents, input: input)
    }
    switch input.kind {
    case .keyUp:
      return Decision(swallow: marks.swallowedTabDown, events: guardEvents, swallowedTabDown: false)
    case .keyDown where shouldSwallow(keyCode: input.keyCode, modifiers: input.modifiers):
      let tab = SwitcherEvent.tab(shift: input.modifiers.contains(.shift))
      return Decision(swallow: true, events: guardEvents + [tab], swallowedTabDown: true)
    case .keyDown:
      return Decision(swallow: false, events: guardEvents, swallowedTabDown: false)
    case .flagsChanged:
      return Decision(
        swallow: false, events: guardEvents, swallowedTabDown: marks.swallowedTabDown)
    }
  }

  private static func decideOther(
    state: SwitcherState, marks: KeyMarks, guardEvents: [SwitcherEvent], input: Input
  ) -> Decision {
    let swallowedKeys = marks.swallowedKeys
    func decision(swallow: Bool, keys: Set<Int64>) -> Decision {
      Decision(
        swallow: swallow, events: guardEvents, swallowedTabDown: marks.swallowedTabDown,
        swallowedEscDown: marks.swallowedEscDown, swallowedKeys: keys)
    }
    let code = input.keyCode
    switch input.kind {
    case .keyUp:
      return decision(
        swallow: swallowedKeys.contains(code), keys: swallowedKeys.subtracting([code]))
    case .keyDown:
      let held = swallowedKeys.contains(code)
      let panelOwnsKeys =
        state.isActive && guardEvents.isEmpty && input.modifiers.contains(.option)
      if (panelOwnsKeys && (held || !input.isRepeat)) || (held && input.isRepeat) {
        return decision(swallow: true, keys: swallowedKeys.union([code]))
      }
      return decision(swallow: false, keys: swallowedKeys.subtracting([code]))
    case .flagsChanged:
      return decision(swallow: false, keys: swallowedKeys)
    }
  }

  private static func decideEscape(
    state: SwitcherState, marks: KeyMarks, guardEvents: [SwitcherEvent], input: Input
  ) -> Decision {
    switch input.kind {
    case .keyUp:
      return Decision(
        swallow: marks.swallowedEscDown, events: guardEvents,
        swallowedTabDown: marks.swallowedTabDown)
    case .keyDown:
      let cancels =
        state.isActive && guardEvents.isEmpty && input.modifiers.contains(.option)
        && !(marks.passedEscDown && input.isRepeat)
      if cancels || marks.swallowedEscDown {
        return Decision(
          swallow: true, events: cancels ? [.reset] : guardEvents,
          swallowedTabDown: marks.swallowedTabDown, swallowedEscDown: true)
      }
      return Decision(
        swallow: false, events: guardEvents, swallowedTabDown: marks.swallowedTabDown,
        passedEscDown: true)
    case .flagsChanged:
      return Decision(
        swallow: false, events: guardEvents, swallowedTabDown: marks.swallowedTabDown,
        swallowedEscDown: marks.swallowedEscDown, passedEscDown: marks.passedEscDown)
    }
  }

  /// Maps a step to a window index. The result wraps in both directions.
  static func index(forStep step: Int, count: Int) -> Int? {
    guard count > 0 else { return nil }
    return ((step % count) + count) % count
  }
}
