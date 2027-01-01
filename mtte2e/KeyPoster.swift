import AppKit
import Foundation

/// Posts planned events and tracks held modifiers so that they can be released.
final class KeyPoster: @unchecked Sendable {
  private let lock = NSLock()
  private var held: Set<KeyModifier> = []
  private let source = CGEventSource(stateID: .hidSystemState)
  /// Key-downs (not modifier changes) that this poster posted. Callers subtract them from the system counter.
  private(set) var postedKeyDowns = 0

  func post(_ planned: PlannedKeyEvent) throws {
    guard
      let event = CGEvent(
        keyboardEventSource: source, virtualKey: planned.keyCode, keyDown: planned.down)
    else { throw Failure(message: "cannot create key event") }
    if planned.modifier != nil { event.type = .flagsChanged }
    event.flags = CGEventFlags(rawValue: planned.flags)
    event.post(tap: .cghidEventTap)
    if planned.modifier == nil && planned.down {
      postedKeyDowns += 1
      if let path = ledgerPath, let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(Data("k\n".utf8))
        try? handle.close()
      }
    }
    lock.withLock {
      guard let modifier = planned.modifier else { return }
      if planned.down { held.insert(modifier) } else { held.remove(modifier) }
    }
  }

  /// Checks the frontmost PID before EACH event. A commit can switch windows in
  /// the middle of a batch, so one check per batch is not enough.
  func run(_ events: [PlannedKeyEvent], delayMs: Int, expectFrontPid: Int32) throws {
    defer { releaseAll() }
    for event in events {
      let front = frontPid()
      guard front == expectFrontPid else {
        throw Failure(
          message:
            "stopped keys: frontmost pid is \(front.map(String.init) ?? "none"), expected \(expectFrontPid)"
        )
      }
      try post(event)
      usleep(UInt32(delayMs) * 1000)
    }
  }

  /// Best effort: post a release for every modifier that is still down.
  func releaseAll() {
    let pending = lock.withLock { held }
    for modifier in pending {
      let remaining = pending.subtracting([modifier])
      try? post(
        PlannedKeyEvent(
          keyCode: modifier.keyCode, down: false, modifier: modifier,
          flags: KeySpec.flags(for: remaining)))
    }
  }
}

func installSignalHandlers(_ poster: KeyPoster) -> [DispatchSourceSignal] {
  [SIGINT, SIGTERM].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
    source.setEventHandler {
      poster.releaseAll()
      finish(128 + number)
    }
    source.resume()
    return source
  }
}
