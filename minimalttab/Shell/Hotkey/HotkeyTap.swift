import CoreGraphics
import Foundation
import os

@MainActor
final class HotkeyTap {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "hotkey")

  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var state = SwitcherState.idle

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
    if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    tap = nil
    source = nil
    apply(.reset)
    Self.log.notice("event tap stopped")
  }

  /// Returns true when the event must not reach other apps.
  fileprivate func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      Self.log.error("event tap disabled by system (\(type.rawValue)); re-enabling")
      apply(.reset)
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    case .keyDown, .keyUp:
      guard Hotkey.shouldSwallow(keyCode: keyCode, modifiers: Self.modifiers(flags))
      else { return false }
      if type == .keyDown {
        apply(.tab(shift: flags.contains(.maskShift)))
      }
      return true
    case .flagsChanged:
      if Hotkey.isOptionRelease(modifiers: Self.modifiers(flags), state: state) {
        apply(.optionReleased)
      }
      return false
    default:
      return false
    }
  }

  private func apply(_ event: SwitcherEvent) {
    let (next, effects) = reduce(state, event)
    state = next
    effects.forEach(Self.run)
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
