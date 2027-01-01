import AppKit
import ApplicationServices
import Foundation

struct Failure: Error { let message: String }

/// The run cannot judge the product: the owner or another app used the Mac.
struct Inconclusive: Error { let reason: String }

func inputCounts() -> InputCounts {
  func count(_ types: [CGEventType]) -> Int {
    types.reduce(0) {
      $0 + Int(CGEventSource.counterForEventType(.hidSystemState, eventType: $1))
    }
  }
  return InputCounts(
    keyDowns: count([.keyDown]),
    mouseDowns: count([.leftMouseDown, .rightMouseDown, .otherMouseDown]),
    scrolls: count([.scrollWheel]))
}

/// The notification that `mttFixture` listens to (same name as `commandName` in `mttFixture/main.swift`).
let fixtureCommandName = Notification.Name("io.github.helgeu.mttFixture.command")

/// Windows smaller than this (points, each side) do not count as app windows: the same floor
/// as `WindowStackOrder.layerZeroCountsByPid` in the app.
let minWindowSide = 50.0

/// `--ledger <path>` (anywhere): every key-down that the harness posts adds one line, so the
/// scenario can subtract its own input from the system-wide counters.
nonisolated(unsafe) var ledgerPath: String?

func ledgerPostedKeyDowns() -> Int {
  guard let path = ledgerPath, let text = try? String(contentsOfFile: path, encoding: .utf8)
  else { return 0 }
  return text.split(separator: "\n").count
}

/// `--field <key>` (anywhere in the arguments) prints one raw value instead of the JSON.
nonisolated(unsafe) var requestedField: String?

/// `--pid <pid>` (anywhere) selects one app instance instead of the bundle ID lookup.
nonisolated(unsafe) var requestedPid: Int32?

func emit(_ object: [String: Any]) {
  if let field = requestedField {
    let value = object[field]
    if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
      print(number.boolValue ? "true" : "false")
    } else {
      print(value.map { "\($0)" } ?? "")
    }
    return
  }
  guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
    let text = String(data: data, encoding: .utf8)
  else { return }
  print(text)
}

/// `--result-file <path>` (anywhere) receives the exit code. `open -W` does not pass
/// the exit code of an app through, so the scripts read it from this file.
nonisolated(unsafe) var resultFile: String?

func finish(_ code: Int32) -> Never {
  if let path = resultFile {
    try? "\(code)\n".write(toFile: path, atomically: true, encoding: .utf8)
  }
  exit(code)
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("mtte2e: \(message)\n".utf8))
  finish(1)
}

func requireTrusted() throws {
  guard AXIsProcessTrusted() else {
    throw Failure(message: "not trusted: allow mtte2e.app in System & App Protection Override")
  }
}

/// The value after `name` in `args`, or nil when `name` is missing or last.
func optionValue(_ name: String, in args: [String]) -> String? {
  guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
  return args[index + 1]
}

func axValue<T>(_ element: AXUIElement, _ attribute: String) -> T? {
  var value: CFTypeRef?
  guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
    return nil
  }
  return value as? T
}

func axWindows(pid: pid_t) -> [AXUIElement] {
  let app = AXUIElementCreateApplication(pid)
  return axValue(app, kAXWindowsAttribute) ?? []
}

func app(bundleID: String) throws -> NSRunningApplication {
  if let pid = requestedPid {
    guard let found = NSRunningApplication(processIdentifier: pid) else {
      throw Failure(message: "no running app with pid \(pid)")
    }
    return found
  }
  guard let found = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
  else { throw Failure(message: "app not running: \(bundleID)") }
  return found
}

/// Reads the live frontmost app from AX. `NSWorkspace` can return a stale value in a
/// tool without a run loop.
func frontPid() -> pid_t? {
  let system = AXUIElementCreateSystemWide()
  if let focused: AXUIElement = axValue(system, kAXFocusedApplicationAttribute) {
    var pid: pid_t = 0
    if AXUIElementGetPid(focused, &pid) == .success { return pid }
  }
  return NSWorkspace.shared.frontmostApplication?.processIdentifier
}

/// The on-screen windows of the window server, front to back.
func onScreenWindowList() -> [[String: Any]] {
  let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
  return (all as? [[String: Any]]) ?? []
}

/// True when the window is at least `minWindowSide` points wide and high.
func isBigWindow(_ window: [String: Any]) -> Bool {
  let bounds = (window[kCGWindowBounds as String] as? [String: Double]) ?? [:]
  return (bounds["Width"] ?? 0) >= minWindowSide && (bounds["Height"] ?? 0) >= minWindowSide
}
