import CoreGraphics
import Foundation

@MainActor
final class HotkeyTap {
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var state = SwitcherState.idle
  private var swallowedTabDown = false
  private var swallowedEscDown = false
  private var passedEscDown = false
  private var swallowedKeys = Set<Int64>()

  /// Receives every effect. Set before `start()`.
  var onEffect: @MainActor (SwitcherEffect) -> Void = { _ in }
  private let report: @MainActor (HotkeySignal) -> Void

  var isActive: Bool { tap != nil }

  init(report: @escaping @MainActor (HotkeySignal) -> Void = { _ in }) {
    self.report = report
  }

  func start() {
    guard tap == nil else { return }
    let mask: CGEventMask =
      (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
      | (1 << CGEventType.flagsChanged.rawValue)
    let context = Unmanaged.passUnretained(self).toOpaque()
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask, callback: hotkeyTapCallback, userInfo: context)
    else {
      report(.failed)
      return
    }
    let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
    if let runLoopSource {
      CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    }
    tap = port
    source = runLoopSource
    CGEvent.tapEnable(tap: port, enable: true)
    report(.created)
  }

  func stop() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFMachPortInvalidate(tap)
    }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    tap = nil
    source = nil
    swallowedTabDown = false
    swallowedEscDown = false
    passedEscDown = false
    swallowedKeys = []
    apply(.reset)
    report(.stopped)
  }

  /// Closes the panel without a commit, for example on screen lock or user switch.
  func interrupt(_ reason: SystemInterruption) {
    let flags = CGEventSource.flagsState(.combinedSessionState)
    guard let event = reason.event(optionHeld: flags.contains(.maskAlternate)) else { return }
    swallowedTabDown = false
    swallowedKeys = []
    apply(event)
  }

  /// Returns true when the event must not reach other apps.
  fileprivate func handle(
    type: CGEventType, keyCode: Int64, flags: CGEventFlags, isRepeat: Bool
  ) -> Bool {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      report(.disabled(type == .tapDisabledByTimeout ? .timeout : .userInput))
      // A Tab held across the disable can deliver a lone key-up to the front app.
      // This is acceptable: a lone key-up is harmless, and a stuck flag is worse.
      swallowedTabDown = false
      swallowedEscDown = false
      passedEscDown = false
      swallowedKeys = []
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      // Key events may be lost while the tap was off. Check the real modifier state.
      let current = Self.modifiers(CGEventSource.flagsState(.combinedSessionState))
      _ = decide(kind: .flagsChanged, keyCode: 0, modifiers: current)
      return false
    case .keyDown, .keyUp, .flagsChanged:
      let kind: Hotkey.InputKind =
        type == .keyDown ? .keyDown : type == .keyUp ? .keyUp : .flagsChanged
      return decide(
        kind: kind, keyCode: keyCode, modifiers: Self.modifiers(flags), isRepeat: isRepeat)
    default:
      return false
    }
  }

  private func decide(
    kind: Hotkey.InputKind, keyCode: Int64, modifiers: KeyModifiers, isRepeat: Bool = false
  ) -> Bool {
    let decision = Hotkey.decide(
      state: state, swallowedTabDown: swallowedTabDown, swallowedEscDown: swallowedEscDown,
      passedEscDown: passedEscDown, swallowedKeys: swallowedKeys,
      input: Hotkey.Input(
        kind: kind, keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat))
    swallowedTabDown = decision.swallowedTabDown
    swallowedEscDown = decision.swallowedEscDown
    passedEscDown = decision.passedEscDown
    swallowedKeys = decision.swallowedKeys
    decision.events.forEach(apply)
    return decision.swallow
  }

  private func apply(_ event: SwitcherEvent) {
    let (next, effects) = reduce(state, event)
    state = next
    for effect in effects {
      onEffect(effect)
    }
  }

  private static func modifiers(_ flags: CGEventFlags) -> KeyModifiers {
    [
      (CGEventFlags.maskAlternate, KeyModifiers.option),
      (.maskShift, .shift),
      (.maskCommand, .command),
      (.maskControl, .control),
    ].reduce(into: KeyModifiers()) { result, pair in
      if flags.contains(pair.0) { result.insert(pair.1) }
    }
  }
}

// The tap source runs on the main run loop, so the callback runs on the main thread.
// Only Sendable values cross into the main-actor closure.
private func hotkeyTapCallback(
  proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  guard let userInfo else { return Unmanaged.passUnretained(event) }
  let address = Int(bitPattern: userInfo)
  let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
  let flags = event.flags.rawValue
  let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
  let swallow = MainActor.assumeIsolated {
    guard let pointer = UnsafeRawPointer(bitPattern: address) else { return false }
    return Unmanaged<HotkeyTap>.fromOpaque(pointer).takeUnretainedValue().handle(
      type: type, keyCode: keyCode, flags: CGEventFlags(rawValue: flags), isRepeat: isRepeat)
  }
  return swallow ? nil : Unmanaged.passUnretained(event)
}
