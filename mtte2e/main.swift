import AppKit
import ApplicationServices
import Foundation

struct Failure: Error { let message: String }

func emit(_ object: Any) {
  guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
    let text = String(data: data, encoding: .utf8)
  else { return }
  print(text)
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("mtte2e: \(message)\n".utf8))
  exit(1)
}

func requireTrusted() throws {
  guard AXIsProcessTrusted() else {
    throw Failure(message: "not trusted: grant Accessibility to the terminal app")
  }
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
  guard let found = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
  else { throw Failure(message: "app not running: \(bundleID)") }
  return found
}

let keyCodes: [String: CGKeyCode] = [
  "tab": 0x30, "opt": 0x3A, "shift": 0x38, "cmd": 0x37, "ctrl": 0x3B,
  "esc": 0x35, "return": 0x24, "space": 0x31, "grave": 0x32,
]

func flags(for modifiers: Set<String>) -> CGEventFlags {
  var result: CGEventFlags = []
  if modifiers.contains("opt") { result.insert(.maskAlternate) }
  if modifiers.contains("shift") { result.insert(.maskShift) }
  if modifiers.contains("cmd") { result.insert(.maskCommand) }
  if modifiers.contains("ctrl") { result.insert(.maskControl) }
  return result
}

/// Spec tokens: `<key>` (press and release), `<modifier>-down`, `<modifier>-up`,
/// and `shift-<key>` (press the key with Shift held).
func postKeys(spec: [String], delayMs: Int) throws {
  var held: Set<String> = []
  func post(_ code: CGKeyCode, down: Bool) throws {
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
      throw Failure(message: "cannot create key event")
    }
    event.flags = flags(for: held)
    event.post(tap: .cghidEventTap)
    usleep(UInt32(delayMs) * 1000)
  }
  for token in spec {
    let parts = token.split(separator: "-").map(String.init)
    if parts.count == 2, parts[1] == "down" || parts[1] == "up", let code = keyCodes[parts[0]] {
      if parts[1] == "down" { held.insert(parts[0]) } else { held.remove(parts[0]) }
      try post(code, down: parts[1] == "down")
    } else if parts.count == 2, let mod = keyCodes[parts[0]], let code = keyCodes[parts[1]] {
      held.insert(parts[0])
      try post(mod, down: true)
      try post(code, down: true)
      try post(code, down: false)
      held.remove(parts[0])
      try post(mod, down: false)
    } else if parts.count == 1, let code = keyCodes[parts[0]] {
      try post(code, down: true)
      try post(code, down: false)
    } else {
      throw Failure(message: "unknown key token: \(token)")
    }
  }
}

func run(_ args: [String]) throws {
  guard let command = args.first else {
    throw Failure(
      message: "usage: mtte2e trusted|keys|front|windows|activate|fixture")
  }
  let rest = Array(args.dropFirst())
  switch command {
  case "trusted":
    let trusted = AXIsProcessTrusted()
    emit(["trusted": trusted])
    if !trusted { exit(1) }
  case "fixture":
    guard let action = rest.first else { throw Failure(message: "usage: fixture <action> [title]") }
    var info = ["action": action]
    if rest.count > 1 { info["title"] = rest[1] }
    DistributedNotificationCenter.default().postNotificationName(
      Notification.Name("io.github.helgeu.mttFixture.command"), object: nil, userInfo: info,
      deliverImmediately: true)
    emit(info)
  case "keys":
    try requireTrusted()
    var delay = 50
    var spec: [String] = []
    var index = 0
    while index < rest.count {
      if rest[index] == "--delay-ms", index + 1 < rest.count, let value = Int(rest[index + 1]) {
        delay = value
        index += 2
      } else {
        spec.append(rest[index])
        index += 1
      }
    }
    try postKeys(spec: spec, delayMs: delay)
    emit(["keys": spec])
  case "front":
    try requireTrusted()
    guard let front = NSWorkspace.shared.frontmostApplication else {
      throw Failure(message: "no frontmost app")
    }
    let axApp = AXUIElementCreateApplication(front.processIdentifier)
    let focused: AXUIElement? = axValue(axApp, kAXFocusedWindowAttribute)
    let title: String = focused.flatMap { axValue($0, kAXTitleAttribute) } ?? ""
    emit([
      "appName": front.localizedName ?? "", "bundleID": front.bundleIdentifier ?? "",
      "pid": Int(front.processIdentifier), "title": title,
    ])
  case "windows":
    try requireTrusted()
    guard let bundleID = rest.first else { throw Failure(message: "usage: windows <bundle-id>") }
    let target = try app(bundleID: bundleID)
    let list: [[String: Any]] = axWindows(pid: target.processIdentifier).map {
      [
        "title": (axValue($0, kAXTitleAttribute) as String?) ?? "",
        "isMinimized": (axValue($0, kAXMinimizedAttribute) as Bool?) ?? false,
      ]
    }
    emit(["bundleID": bundleID, "windows": list])
  case "activate":
    try requireTrusted()
    guard let bundleID = rest.first else {
      throw Failure(message: "usage: activate <bundle-id> [title]")
    }
    let target = try app(bundleID: bundleID)
    target.activate()
    if rest.count > 1 {
      let match = axWindows(pid: target.processIdentifier).first {
        (axValue($0, kAXTitleAttribute) as String?) == rest[1]
      }
      guard let window = match else { throw Failure(message: "no window titled \(rest[1])") }
      AXUIElementPerformAction(window, kAXRaiseAction as CFString)
      AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
    usleep(300_000)
    emit(["activated": bundleID])
  default:
    throw Failure(message: "unknown command: \(command)")
  }
}

do {
  try run(Array(CommandLine.arguments.dropFirst()))
} catch let failure as Failure {
  fail(failure.message)
} catch {
  fail("\(error)")
}
