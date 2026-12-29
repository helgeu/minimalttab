import CoreGraphics
import Foundation
import os

@MainActor
final class HotkeyTap {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "hotkey")

  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var state = SwitcherState.idle
  private var swallowedTabDown = false

  /// Receives every effect after it is logged. Set before `start()`.
  var onEffect: (SwitcherEffect) -> Void = { _ in }

  var isRunning: Bool { tap != nil }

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
      Self.log.error("event tap creation failed")
      return
    }
    let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
    if let runLoopSource {
      CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    }
    tap = port
    source = runLoopSource
    CGEvent.tapEnable(tap: port, enable: true)
    Self.log.notice("event tap created")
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
    apply(.reset)
    Self.log.notice("event tap stopped")
  }

  /// Returns true when the event must not reach other apps.
  fileprivate func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      Self.log.error("event tap disabled by system (\(type.rawValue)); re-enabling")
      // A Tab held across the disable can deliver a lone key-up to the front app.
      // This is acceptable: a lone key-up is harmless, and a stuck flag is worse.
      swallowedTabDown = false
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      // Key events may be lost while the tap was off. Check the real modifier state.
      let current = Self.modifiers(CGEventSource.flagsState(.combinedSessionState))
      _ = decide(kind: .flagsChanged, keyCode: 0, modifiers: current)
      return false
    case .keyDown, .keyUp, .flagsChanged:
      let kind: Hotkey.InputKind =
        type == .keyDown ? .keyDown : type == .keyUp ? .keyUp : .flagsChanged
      return decide(kind: kind, keyCode: keyCode, modifiers: Self.modifiers(flags))
    default:
      return false
    }
  }

  private func decide(kind: Hotkey.InputKind, keyCode: Int64, modifiers: KeyModifiers) -> Bool {
    let decision = Hotkey.decide(
      state: state, swallowedTabDown: swallowedTabDown,
      input: Hotkey.Input(kind: kind, keyCode: keyCode, modifiers: modifiers))
    swallowedTabDown = decision.swallowedTabDown
    decision.events.forEach(apply)
    return decision.swallow
  }

  private func apply(_ event: SwitcherEvent) {
    let (next, effects) = reduce(state, event)
    state = next
    for effect in effects {
      Self.run(effect)
      onEffect(effect)
    }
  }

  private static func run(_ effect: SwitcherEffect) {
    switch effect {
    case .show(let step): log.notice("show step=\(step)")
    case .select(let step): log.notice("select step=\(step)")
    case .commit(let step): log.notice("commit step=\(step)")
    case .hide: log.notice("hide")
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
  let swallow = MainActor.assumeIsolated {
    guard let pointer = UnsafeRawPointer(bitPattern: address) else { return false }
    return Unmanaged<HotkeyTap>.fromOpaque(pointer).takeUnretainedValue().handle(
      type: type, keyCode: keyCode, flags: CGEventFlags(rawValue: flags))
  }
  return swallow ? nil : Unmanaged.passUnretained(event)
}
