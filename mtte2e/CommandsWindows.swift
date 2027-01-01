import AppKit
import ApplicationServices
import Foundation

func runWindows(_ args: [String]) throws {
  try requireTrusted()
  guard let bundleID = args.first else { throw Failure(message: "usage: windows <bundle-id>") }
  let target = try app(bundleID: bundleID)
  let list: [(title: String, minimized: Bool)] = axWindows(pid: target.processIdentifier).map {
    (
      (axValue($0, kAXTitleAttribute) as String?) ?? "",
      (axValue($0, kAXMinimizedAttribute) as Bool?) ?? false
    )
  }
  emit([
    "bundleID": bundleID,
    "isHidden": target.isHidden,
    "windows": list.map { ["title": $0.title, "isMinimized": $0.minimized] },
    "titles": list.map(\.title).joined(separator: ","),
    "minimizedTitles": list.filter(\.minimized).map(\.title).joined(separator: ","),
  ])
}

/// Counts the layer-0 windows of each app that are big enough, on screen and off screen.
private func layerZeroCounts() -> [pid_t: (on: Int, off: Int)] {
  let list = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
  var counts: [pid_t: (on: Int, off: Int)] = [:]
  for window in list where (window[kCGWindowLayer as String] as? Int) == 0 {
    guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, isBigWindow(window)
    else { continue }
    var entry = counts[pid] ?? (0, 0)
    if (window[kCGWindowIsOnscreen as String] as? Bool) == true {
      entry.on += 1
    } else {
      entry.off += 1
    }
    counts[pid] = entry
  }
  return counts
}

/// Needs no permission. Prints counts only, never window titles.
func runCGWindows(_ args: [String]) {
  let counts = layerZeroCounts()
  let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
  emit([
    "apps": apps.map { app -> [String: Any] in
      let entry = counts[app.processIdentifier] ?? (0, 0)
      return [
        "pid": Int(app.processIdentifier), "name": app.localizedName ?? "",
        "onScreen": entry.on, "offScreen": entry.off, "isHidden": app.isHidden,
      ]
    }
  ])
}

func runAXRecord(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid, let target = NSRunningApplication(processIdentifier: pid) else {
    throw Failure(message: "usage: ax-record --pid <pid> [--macos <version>]")
  }
  let windows: [[String: Any]] = axWindows(pid: pid).map { window in
    var entry: [String: Any] = [
      "title": (axValue(window, kAXTitleAttribute) as String?) ?? "",
      "isMinimized": (axValue(window, kAXMinimizedAttribute) as Bool?) ?? false,
    ]
    entry["role"] = axValue(window, kAXRoleAttribute) as String?
    entry["subrole"] = axValue(window, kAXSubroleAttribute) as String?
    return entry
  }
  emit([
    "schemaVersion": 1,
    "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
    "appHidden": target.isHidden,
    "windows": windows,
  ])
}

func runActivate(_ args: [String]) throws {
  try requireTrusted()
  guard let bundleID = args.first else {
    throw Failure(message: "usage: activate <bundle-id> [title]")
  }
  let target = try app(bundleID: bundleID)
  target.activate()
  var warnings: [String] = []
  if args.count > 1 {
    let match = axWindows(pid: target.processIdentifier).first {
      (axValue($0, kAXTitleAttribute) as String?) == args[1]
    }
    guard let window = match else { throw Failure(message: "no window titled \(args[1])") }
    let raise = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    if raise != .success { warnings.append("raise failed: \(raise.rawValue)") }
    let main = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    if main != .success { warnings.append("set main failed: \(main.rawValue)") }
  }
  usleep(300_000)
  emit(["activated": bundleID, "warnings": warnings])
}

func runCloseWindows(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid else { throw Failure(message: "usage: close-windows --pid <pid>") }
  var closed = 0
  for window in axWindows(pid: pid) {
    guard let button: AXUIElement = axValue(window, kAXCloseButtonAttribute) else { continue }
    if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { closed += 1 }
  }
  guard closed > 0 else { throw Failure(message: "no window closed for pid \(pid)") }
  emit(["closed": closed])
}

/// The frontmost on-screen window of layer 0. Floating windows of other apps (layer > 0,
/// such as Outlook) do not count. `--own <pid>` also counts the windows of that app at
/// layers 0 to 8. `--pid` keeps only the windows of that app at layers 0 to 8, so the
/// caller can read its level.
func runTopWindow(_ args: [String]) {
  let own = optionValue("--own", in: args).flatMap { Int($0) }
  let top = onScreenWindowList().first { window in
    let layer = (window[kCGWindowLayer as String] as? Int) ?? -1
    let owner = (window[kCGWindowOwnerPID as String] as? Int) ?? -1
    if let pid = requestedPid {
      return owner == Int(pid) && (0...8).contains(layer) && isBigWindow(window)
    }
    return (layer == 0 || (owner == own && (0...8).contains(layer))) && isBigWindow(window)
  }
  emit([
    "pid": (top?[kCGWindowOwnerPID as String] as? Int) ?? -1,
    "layer": (top?[kCGWindowLayer as String] as? Int) ?? -1,
    "owner": (top?[kCGWindowOwnerName as String] as? String) ?? "",
  ])
}
