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

func run(_ args: [String]) throws {
  guard let command = args.first else {
    throw Failure(
      message:
        "usage: mtte2e capture|trusted|fixture|modifiers|keys|dump-window|front|input-counts|interference|windows|cg-windows|ax-record|offspace-probe|fullscreen-exit-probe|activate|menu-item|menu-state|status-item|top-window|panel-speed|close-windows"
    )
  }
  let rest = Array(args.dropFirst())
  switch command {
  case "capture": try runCapture(rest)
  case "trusted":
    let trusted = AXIsProcessTrusted()
    emit(["trusted": trusted])
    if !trusted { finish(1) }
  case "fixture":
    guard let action = rest.first else { throw Failure(message: "usage: fixture <action> [title]") }
    var info = ["action": action]
    if rest.count > 1 { info["title"] = rest[1] }
    if let pid = requestedPid { info["pid"] = String(pid) }
    DistributedNotificationCenter.default().postNotificationName(
      fixtureCommandName, object: nil, userInfo: info,
      deliverImmediately: true)
    emit(info)
  case "modifiers":
    let state = CGEventSource.flagsState(.hidSystemState)
    emit([
      "option": state.contains(.maskAlternate), "shift": state.contains(.maskShift),
      "command": state.contains(.maskCommand), "control": state.contains(.maskControl),
    ])
  case "keys":
    let request = try KeySpec.parseArguments(rest).mapError { Failure(message: $0.message) }.get()
    let events = try KeySpec.parse(request.tokens).mapError { Failure(message: $0.message) }.get()
    try requireTrusted()
    let startPid = frontPid()
    guard startPid == request.expectFrontPid else {
      throw Failure(
        message:
          "refusing to post keys: frontmost pid is \(startPid.map(String.init) ?? "none"), expected \(request.expectFrontPid)"
      )
    }
    let poster = KeyPoster()
    let sources = installSignalHandlers(poster)
    defer {
      for source in sources { source.cancel() }
    }
    try poster.run(events, delayMs: request.delayMs, expectFrontPid: request.expectFrontPid)
    emit(["keys": request.tokens])
  case "dump-window":
    guard let pid = requestedPid, let title = rest.first else {
      throw Failure(message: "usage: dump-window <title> --pid <pid> < dump.json")
    }
    let input = FileHandle.standardInput.readDataToEndOfFile()
    guard let root = try JSONSerialization.jsonObject(with: input) as? [String: Any],
      let windows = root["windows"] as? [[String: Any]]
    else { throw Failure(message: "stdin is not a window dump") }
    guard
      let match = windows.first(where: {
        ($0["pid"] as? Int) == Int(pid) && ($0["title"] as? String) == title
      })
    else { throw Failure(message: "window not in dump") }
    emit(match)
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
  case "input-counts":
    let now = inputCounts()
    emit(["csv": "\(now.keyDowns),\(now.mouseDowns),\(now.scrolls)"])
  case "interference":
    // Judges a failed check. `--allowed <pid,...>` are the run's own processes; `--baseline k,m,s`
    // is `input-counts` at scenario start; `--ledger` lists the key-downs that the harness posted.
    try requireTrusted()
    func list(_ name: String) -> [Int] {
      guard let index = rest.firstIndex(of: name), rest.indices.contains(index + 1)
      else { return [] }
      return rest[index + 1].split(separator: ",").compactMap { Int($0) }
    }
    let allowed = Set(list("--allowed").map { Int32($0) })
    let base = list("--baseline")
    let baseline =
      base.count == 3
      ? InputCounts(keyDowns: base[0], mouseDowns: base[1], scrolls: base[2]) : inputCounts()
    let foreign = InputCounts.foreign(
      baseline: baseline, now: inputCounts(), posted: InputCounts(keyDowns: ledgerPostedKeyDowns()))
    switch judgeFailure(frontPid: frontPid(), allowedPids: allowed, foreign: foreign) {
    case .inconclusive(let reason): emit(["inconclusive": true, "reason": reason, "hint": ""])
    case .product(let hint): emit(["inconclusive": false, "reason": "", "hint": hint ?? ""])
    }
  case "windows":
    try requireTrusted()
    guard let bundleID = rest.first else { throw Failure(message: "usage: windows <bundle-id>") }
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
  case "cg-windows":
    // Needs no permission. Prints counts only, never window titles.
    let list = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
    var counts: [pid_t: (on: Int, off: Int)] = [:]
    for window in list where (window[kCGWindowLayer as String] as? Int) == 0 {
      guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
        let bounds = window[kCGWindowBounds as String] as? [String: Double],
        (bounds["Width"] ?? 0) >= minWindowSide, (bounds["Height"] ?? 0) >= minWindowSide
      else { continue }
      var entry = counts[pid] ?? (0, 0)
      if (window[kCGWindowIsOnscreen as String] as? Bool) == true {
        entry.on += 1
      } else {
        entry.off += 1
      }
      counts[pid] = entry
    }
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
  case "ax-record":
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
  case "offspace-probe":
    try offspaceProbe(rest)
  case "fullscreen-exit-probe":
    try fullscreenExitProbe(rest)
  case "activate":
    try requireTrusted()
    guard let bundleID = rest.first else {
      throw Failure(message: "usage: activate <bundle-id> [title]")
    }
    let target = try app(bundleID: bundleID)
    target.activate()
    var warnings: [String] = []
    if rest.count > 1 {
      let match = axWindows(pid: target.processIdentifier).first {
        (axValue($0, kAXTitleAttribute) as String?) == rest[1]
      }
      guard let window = match else { throw Failure(message: "no window titled \(rest[1])") }
      let raise = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
      if raise != .success { warnings.append("raise failed: \(raise.rawValue)") }
      let main = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
      if main != .success { warnings.append("set main failed: \(main.rawValue)") }
    }
    usleep(300_000)
    emit(["activated": bundleID, "warnings": warnings])
  case "menu-item":
    // Press the status item of --pid, then the menu item with the given title.
    try requireTrusted()
    guard let pid = requestedPid, let title = rest.first else {
      throw Failure(message: "usage: menu-item <title> --pid <pid>")
    }
    var gapMs: UInt32?
    if let index = rest.firstIndex(of: "--again-after-ms"), index + 1 < rest.count {
      gapMs = UInt32(rest[index + 1])
    }
    func pressOnce() throws {
      let axApp = AXUIElementCreateApplication(pid)
      guard let bar: AXUIElement = axValue(axApp, "AXExtrasMenuBar"),
        let extras: [AXUIElement] = axValue(bar, kAXChildrenAttribute), let item = extras.first
      else { throw Failure(message: "no status item for pid \(pid)") }
      let pressed = AXUIElementPerformAction(item, kAXPressAction as CFString)
      // The press starts menu tracking; the call can report cannotComplete although the menu opens.
      guard pressed == .success || pressed == .cannotComplete else {
        throw Failure(message: "could not press the status item (\(pressed.rawValue))")
      }
      var target: AXUIElement?
      for _ in 0..<20 where target == nil {
        usleep(50_000)
        let menus: [AXUIElement] = axValue(item, kAXChildrenAttribute) ?? []
        let entries: [AXUIElement] = menus.flatMap { axValue($0, kAXChildrenAttribute) ?? [] }
        target = entries.first { (axValue($0, kAXTitleAttribute) as String?) == title }
      }
      guard let entry = target else { throw Failure(message: "menu item not found: \(title)") }
      let done = AXUIElementPerformAction(entry, kAXPressAction as CFString)
      guard done == .success || done == .cannotComplete else {
        throw Failure(message: "could not press \(title) (\(done.rawValue))")
      }
    }
    try pressOnce()
    if let gapMs {
      usleep(gapMs * 1000)
      try pressOnce()
    }
    emit(["pressed": title])
  case "menu-state":
    // Open the status menu of --pid and list "title=enabled" for each item, then close the menu.
    try requireTrusted()
    guard let pid = requestedPid else { throw Failure(message: "usage: menu-state --pid <pid>") }
    let axApp = AXUIElementCreateApplication(pid)
    guard let bar: AXUIElement = axValue(axApp, "AXExtrasMenuBar"),
      let extras: [AXUIElement] = axValue(bar, kAXChildrenAttribute), let item = extras.first
    else { throw Failure(message: "no status item for pid \(pid)") }
    let pressed = AXUIElementPerformAction(item, kAXPressAction as CFString)
    guard pressed == .success || pressed == .cannotComplete else {
      throw Failure(message: "could not press the status item (\(pressed.rawValue))")
    }
    var lines: [String] = []
    for _ in 0..<20 where lines.isEmpty {
      usleep(50_000)
      let menus: [AXUIElement] = axValue(item, kAXChildrenAttribute) ?? []
      lines = menus.flatMap { axValue($0, kAXChildrenAttribute) ?? [] }.compactMap {
        (entry: AXUIElement) -> String? in
        let title: String = axValue(entry, kAXTitleAttribute) ?? ""
        guard !title.isEmpty else { return nil }
        return "\(title)=\((axValue(entry, kAXEnabledAttribute) as Bool?) ?? false)"
      }
    }
    for menu in (axValue(item, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
      _ = AXUIElementPerformAction(menu, "AXCancel" as CFString)
    }
    emit(["items": lines.joined(separator: "|")])
  case "status-item":
    // Size and position of the status item of --pid, for the smoke check.
    try requireTrusted()
    guard let pid = requestedPid else { throw Failure(message: "usage: status-item --pid <pid>") }
    let axApp = AXUIElementCreateApplication(pid)
    guard let bar: AXUIElement = axValue(axApp, "AXExtrasMenuBar"),
      let extras: [AXUIElement] = axValue(bar, kAXChildrenAttribute), let item = extras.first
    else { throw Failure(message: "no status item for pid \(pid)") }
    var size = CGSize.zero
    var origin = CGPoint.zero
    if let v: AXValue = axValue(item, kAXSizeAttribute) { AXValueGetValue(v, .cgSize, &size) }
    if let v: AXValue = axValue(item, kAXPositionAttribute) {
      AXValueGetValue(v, .cgPoint, &origin)
    }
    let screens = NSScreen.screens.map { s -> CGRect in
      // AX uses top-left origin on the primary screen; convert AppKit frames.
      let top = NSScreen.screens[0].frame.maxY
      return CGRect(
        x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }
    let frame = CGRect(origin: origin, size: size)
    emit([
      "width": size.width, "height": size.height, "x": origin.x, "y": origin.y,
      "onScreen": screens.contains { $0.intersects(frame) },
    ])
  case "top-window":
    // The frontmost on-screen window of layer 0. Floating windows of other apps (layer > 0,
    // such as Outlook) do not count. `--own <pid>` also counts the windows of that app at
    // layers 0 to 8. `--pid` keeps only the windows of that app at layers 0 to 8, so the
    // caller can read its level.
    var own: Int?
    if let index = rest.firstIndex(of: "--own"), index + 1 < rest.count {
      own = Int(rest[index + 1])
    }
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
    let list = (all as? [[String: Any]]) ?? []
    let top = list.first { window in
      let layer = (window[kCGWindowLayer as String] as? Int) ?? -1
      let bounds = (window[kCGWindowBounds as String] as? [String: Double]) ?? [:]
      let big = (bounds["Width"] ?? 0) >= minWindowSide && (bounds["Height"] ?? 0) >= minWindowSide
      let owner = (window[kCGWindowOwnerPID as String] as? Int) ?? -1
      if let pid = requestedPid { return owner == Int(pid) && (0...8).contains(layer) && big }
      return (layer == 0 || (owner == own && (0...8).contains(layer))) && big
    }
    emit([
      "pid": (top?[kCGWindowOwnerPID as String] as? Int) ?? -1,
      "layer": (top?[kCGWindowLayer as String] as? Int) ?? -1,
      "owner": (top?[kCGWindowOwnerName as String] as? String) ?? "",
    ])
  case "panel-speed":
    // Key-to-panel time: from posting the Tab key of Option+Tab until a window of the app
    // `--pid` is on screen. `--expect-front-pid` is the fixture that must be in front.
    // Cold presses follow `--idle-ms` of idle time; warm presses follow each other after 300 ms.
    try requireTrusted()
    guard let appPid = requestedPid else {
      throw Failure(
        message:
          "usage: panel-speed --pid <app pid> --expect-front-pid <pid> [--cold N] [--warm N] [--idle-ms N] [--median-limit-ms N] [--p95-limit-ms N] [--first-limit-ms N]"
      )
    }
    func option(_ name: String, _ fallback: Int) -> Int {
      guard let index = rest.firstIndex(of: name), index + 1 < rest.count,
        let value = Int(rest[index + 1])
      else { return fallback }
      return value
    }
    let expectFront = Int32(option("--expect-front-pid", 0))
    let coldCount = option("--cold", 5)
    let warmCount = option("--warm", 20)
    let idleMs = option("--idle-ms", 3000)
    let targetMs = Double(option("--target-ms", 100))
    let medianLimit = Double(option("--median-limit-ms", 130))
    let p95Limit = Double(option("--p95-limit-ms", 250))
    let firstLimit = Double(option("--first-limit-ms", 130))
    let timeoutMs = 2000
    // Events: Option down, Tab down, Tab up (with the Option flag set).
    let planned = try KeySpec.parse(["opt-down", "tab"]).mapError { Failure(message: $0.message) }
      .get()
    guard planned.count == 3 else { throw Failure(message: "need Option down, Tab down, Tab up") }
    let optionDown = [planned[0]]
    let tab = [planned[1], planned[2]]
    let poster = KeyPoster()
    let sources = installSignalHandlers(poster)
    defer {
      for source in sources { source.cancel() }
    }
    func panelVisible() -> Bool {
      let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
      return ((all as? [[String: Any]]) ?? []).contains { window in
        let bounds = (window[kCGWindowBounds as String] as? [String: Double]) ?? [:]
        return (window[kCGWindowOwnerPID as String] as? Int) == Int(appPid)
          && (bounds["Width"] ?? 0) >= minWindowSide && (bounds["Height"] ?? 0) >= minWindowSide
      }
    }
    func waitFor(visible: Bool, timeoutMs: Int) -> Bool {
      let start = DispatchTime.now().uptimeNanoseconds
      while panelVisible() != visible {
        if Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) > timeoutMs {
          return false
        }
        usleep(500)
      }
      return true
    }
    func press() throws -> Double? {
      guard waitFor(visible: false, timeoutMs: timeoutMs) else {
        throw Failure(message: "panel visible before the key press")
      }
      var settled = false
      for _ in 0..<30 where !settled {
        settled = frontPid() == expectFront
        if !settled {
          NSRunningApplication(processIdentifier: expectFront)?.activate()
          usleep(100_000)
        }
      }
      guard settled else {
        let now = frontPid().map(String.init) ?? "none"
        throw Failure(message: "frontmost pid is \(now), not \(expectFront), after 3 s")
      }
      let inputBefore = inputCounts()
      let postedBefore = poster.postedKeyDowns
      try poster.post(optionDown[0])
      usleep(20_000)
      let started = DispatchTime.now().uptimeNanoseconds
      try poster.post(tab[0])
      let shown = waitFor(visible: true, timeoutMs: timeoutMs)
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
      let frontAfter = frontPid()
      try poster.post(tab[1])
      poster.releaseAll()
      // Own key-downs come from the poster counter (Tab here), so a change of the planned keys cannot shift the result.
      let foreign = InputCounts.foreign(
        baseline: inputBefore, now: inputCounts(),
        posted: InputCounts(keyDowns: poster.postedKeyDowns - postedBefore))
      if case .inconclusive(let reason) = judgeFailure(
        frontPid: frontAfter, allowedPids: [expectFront, appPid], foreign: foreign)
      {
        throw Inconclusive(reason: reason)
      }
      guard waitFor(visible: false, timeoutMs: timeoutMs) else {
        throw Failure(message: "panel did not close after the release")
      }
      return shown ? elapsed : nil
    }
    func stats(_ values: [Double]) -> [String: Any] {
      let sorted = values.sorted()
      guard !sorted.isEmpty else { return ["n": 0] }
      let mid = sorted.count / 2
      let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
      let p95 = sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)]
      func round1(_ v: Double) -> String { String(format: "%.1f", v) }
      return [
        "n": sorted.count, "min": round1(sorted[0]), "median": round1(median),
        "p95": round1(p95), "max": round1(sorted[sorted.count - 1]),
      ]
    }
    var cold: [Double] = []
    var warm: [Double] = []
    var misses = 0
    do {
      for _ in 0..<coldCount {
        usleep(UInt32(idleMs) * 1000)
        if let ms = try press() { cold.append(ms) } else { misses += 1 }
      }
      for _ in 0..<warmCount {
        usleep(300_000)
        if let ms = try press() { warm.append(ms) } else { misses += 1 }
      }
    } catch let stop as Inconclusive {
      poster.releaseAll()
      emit(["verdict": "INCONCLUSIVE", "reason": stop.reason])
      finish(0)
    }
    let all = stats(cold + warm)
    let median = Double((all["median"] as? String) ?? "") ?? .infinity
    let warmStats = stats(warm)
    let warmP95 = Double((warmStats["p95"] as? String) ?? "") ?? .infinity
    var failures: [String] = []
    if misses > 0 { failures.append("\(misses) press(es) showed no panel within \(timeoutMs) ms") }
    if median > medianLimit {
      let text = String(format: "%.1f", median)
      failures.append("median \(text) ms is above the \(Int(medianLimit)) ms limit")
    }
    if warmP95 > p95Limit {
      failures.append(
        "warm p95 \(String(format: "%.1f", warmP95)) ms is above the \(Int(p95Limit)) ms limit")
    }
    if firstLimit > 0, let first = cold.first, first > firstLimit {
      failures.append(
        "first press after idle \(String(format: "%.1f", first)) ms is above the \(Int(firstLimit)) ms limit"
      )
    }
    emit([
      "cold": stats(cold), "warm": warmStats, "all": all, "misses": misses,
      "firstPressMs": cold.first.map { String(format: "%.1f", $0) } ?? "none",
      "coldSamples": cold.map { String(format: "%.1f", $0) }.joined(separator: ","),
      "warmSamples": warm.map { String(format: "%.1f", $0) }.joined(separator: ","),
      "targetMiss": median > targetMs,
      "limits": [
        "targetMs": targetMs, "medianMs": medianLimit, "warmP95Ms": p95Limit, "firstMs": firstLimit,
      ],
      "failures": failures.joined(separator: "; "),
      "verdict": failures.isEmpty ? "PASS" : "FAIL",
    ])
  case "close-windows":
    try requireTrusted()
    guard let pid = requestedPid else { throw Failure(message: "usage: close-windows --pid <pid>") }
    var closed = 0
    for window in axWindows(pid: pid) {
      guard let button: AXUIElement = axValue(window, kAXCloseButtonAttribute) else { continue }
      if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { closed += 1 }
    }
    guard closed > 0 else { throw Failure(message: "no window closed for pid \(pid)") }
    emit(["closed": closed])
  default:
    throw Failure(message: "unknown command: \(command)")
  }
}

/// Holds the AX elements of fixture windows, puts some in full screen (each on its own Space),
/// and reads the held elements again. Phases pause on gate files so the script can look
/// at MinimAltTab in between: the probe writes `<gate>/phaseN` and waits for `<gate>/goN`.
/// Usage: offspace-probe --pid P --gate DIR <fullscreenTitles> <closeTitle>
func offspaceProbe(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid, let gateIndex = args.firstIndex(of: "--gate"),
    gateIndex + 1 < args.count
  else { throw Failure(message: "usage: offspace-probe --pid P --gate DIR <titles> <closeTitle>") }
  let gate = args[gateIndex + 1]
  let plain = args.enumerated().filter { $0.offset != gateIndex && $0.offset != gateIndex + 1 }
    .map(\.element)
  guard plain.count == 2 else { throw Failure(message: "need <titles> and <closeTitle>") }
  let fullTitles = plain[0].split(separator: ",").map(String.init)
  let closeTitle = plain[1]
  let held: [(title: String, element: AXUIElement)] = axWindows(pid: pid).map {
    ((axValue($0, kAXTitleAttribute) as String?) ?? "", $0)
  }
  func post(_ action: String, _ title: String) {
    DistributedNotificationCenter.default().postNotificationName(
      fixtureCommandName, object: nil,
      userInfo: ["action": action, "title": title, "pid": String(pid)],
      deliverImmediately: true)
  }
  func report(_ phase: String) -> [String: Any] {
    var listed: CFTypeRef?
    let listCode = AXUIElementCopyAttributeValue(
      AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &listed)
    let titles = ((listed as? [AXUIElement]) ?? []).map {
      (axValue($0, kAXTitleAttribute) as String?) ?? ""
    }
    var reads: [String: String] = [:]
    for entry in held {
      var role: CFTypeRef?
      var title: CFTypeRef?
      let roleCode = AXUIElementCopyAttributeValue(
        entry.element, kAXRoleAttribute as CFString, &role)
      let titleCode = AXUIElementCopyAttributeValue(
        entry.element, kAXTitleAttribute as CFString, &title)
      let roleText = (role as? String) ?? "-"
      let titleText = (title as? String) ?? "-"
      reads[entry.title] =
        "role=\(roleCode.rawValue)/\(roleText) title=\(titleCode.rawValue)/\(titleText)"
    }
    return [
      "phase": phase, "listCode": Int(listCode.rawValue), "listed": titles.joined(separator: ","),
      "held": reads,
    ]
  }
  func output(_ object: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
      let text = String(data: data, encoding: .utf8)
    {
      print(text)
      fflush(stdout)
    }
  }
  func gateWait(_ number: Int) throws {
    try? FileManager.default.createDirectory(atPath: gate, withIntermediateDirectories: true)
    try "x".write(toFile: "\(gate)/phase\(number)", atomically: true, encoding: .utf8)
    for _ in 0..<300 {
      if FileManager.default.fileExists(atPath: "\(gate)/go\(number)") { return }
      usleep(100_000)
    }
    throw Failure(message: "gate go\(number) timed out")
  }
  output(report("before"))
  try gateWait(0)
  for title in fullTitles {
    post("fullscreen", title)
    sleep(4)
  }
  output(report("after-fullscreen"))
  try gateWait(1)
  if let target = held.first(where: { $0.title == fullTitles[0] }) {
    let raise = AXUIElementPerformAction(target.element, kAXRaiseAction as CFString)
    let main = AXUIElementSetAttributeValue(
      target.element, kAXMainAttribute as CFString, kCFBooleanTrue)
    sleep(3)
    let appElement = AXUIElementCreateApplication(pid)
    var focused: CFTypeRef?
    let focusCode = AXUIElementCopyAttributeValue(
      appElement, kAXFocusedWindowAttribute as CFString, &focused)
    let focusedTitle = focused.flatMap { axValue($0 as! AXUIElement, kAXTitleAttribute) as String? }
    output([
      "phase": "after-raise-of-held-\(target.title)", "raiseCode": Int(raise.rawValue),
      "mainCode": Int(main.rawValue), "focusedCode": Int(focusCode.rawValue),
      "focusedTitle": focusedTitle ?? "-",
    ])
  }
  post("close", closeTitle)
  sleep(3)
  output(report("after-close"))
  try gateWait(2)
}

/// Holds the AX elements of all fixture windows, then waits for `<gate>/go0`. The script puts
/// windows in full screen and starts MinimAltTab meanwhile. After go0 the probe reads
/// `AXFullScreen` of each entered window into `<gate>/state-<title>` (true, false or unknown),
/// so the script can check the start state. After go1 it leaves full screen by AX
/// (`AXFullScreen` false on the held elements), with the fixture toggle as fallback for a window
/// that the write did not move. It writes `<gate>/phaseN` when it is ready for `goN`, for
/// N = 0, 1, 2, and ends after go2.
/// Usage: fullscreen-exit-probe --pid P --gate DIR <titlesInEntryOrder>
func fullscreenExitProbe(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid, let gateIndex = args.firstIndex(of: "--gate"),
    gateIndex + 1 < args.count
  else { throw Failure(message: "usage: fullscreen-exit-probe --pid P --gate DIR <titles>") }
  let gate = args[gateIndex + 1]
  let plain = args.enumerated().filter { $0.offset != gateIndex && $0.offset != gateIndex + 1 }
    .map(\.element)
  guard plain.count == 1 else { throw Failure(message: "need <titlesInEntryOrder>") }
  let entered = plain[0].split(separator: ",").map(String.init)
  var held: [String: AXUIElement] = [:]
  for element in axWindows(pid: pid) {
    if let title: String = axValue(element, kAXTitleAttribute) { held[title] = element }
  }
  func line(_ object: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
      let text = String(data: data, encoding: .utf8)
    {
      print(text)
      fflush(stdout)
      let logPath = "\(gate)/probe.log"
      try? FileManager.default.createDirectory(atPath: gate, withIntermediateDirectories: true)
      if !FileManager.default.fileExists(atPath: logPath) {
        FileManager.default.createFile(atPath: logPath, contents: nil)
      }
      if let handle = FileHandle(forWritingAtPath: logPath) {
        handle.seekToEndOfFile()
        handle.write(Data((text + "\n").utf8))
        try? handle.close()
      }
    }
  }
  func gateStep(_ name: String, wait: String?) throws {
    try? FileManager.default.createDirectory(atPath: gate, withIntermediateDirectories: true)
    try "x".write(toFile: "\(gate)/\(name)", atomically: true, encoding: .utf8)
    guard let wait else { return }
    for _ in 0..<1200 {
      if FileManager.default.fileExists(atPath: "\(gate)/\(wait)") { return }
      usleep(100_000)
    }
    throw Failure(message: "gate \(wait) timed out")
  }
  func fullScreenState(_ element: AXUIElement) -> (code: Int, value: Bool?) {
    var value: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &value)
    return (Int(code.rawValue), value as? Bool)
  }
  for title in entered where held[title] == nil {
    throw Failure(message: "no AX window titled \(title) before full screen")
  }
  line(["phase": "held", "titles": held.keys.sorted()])
  try gateStep("phase0", wait: "go0")
  for title in entered {
    guard let element = held[title] else { continue }
    let state = fullScreenState(element)
    let stateText = state.value.map { $0 ? "true" : "false" } ?? "unknown"
    try stateText.write(toFile: "\(gate)/state-\(title)", atomically: true, encoding: .utf8)
    line([
      "phase": "before-exit", "title": title, "readCode": state.code, "fullScreen": stateText,
    ])
  }
  try gateStep("phase1", wait: "go1")
  var writes: [String: Int] = [:]
  var states: [String: Bool?] = [:]
  for title in FullScreenExit.order(entered: entered) {
    guard let element = held[title] else { continue }
    writes[title] = Int(
      AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, kCFBooleanFalse).rawValue)
    sleep(3)
    let state = fullScreenState(element)
    states[title] = .some(state.value)
    let stillText = state.value.map { $0 ? "true" : "false" } ?? "unknown"
    line([
      "phase": "exit", "title": title, "writeCode": writes[title] ?? -1,
      "readCode": state.code, "stillFullScreen": stillText,
    ])
  }
  for title in FullScreenExit.needsToggle(entered: entered, stillFullScreen: states) {
    DistributedNotificationCenter.default().postNotificationName(
      fixtureCommandName, object: nil,
      userInfo: ["action": "fullscreen", "title": title, "pid": String(pid)],
      deliverImmediately: true)
    sleep(3)
    line(["phase": "toggle-fallback", "title": title])
  }
  try gateStep("phase2", wait: "go2")
}

var arguments = Array(CommandLine.arguments.dropFirst())
if let index = arguments.firstIndex(of: "--pid"), index + 1 < arguments.count {
  requestedPid = Int32(arguments[index + 1])
  arguments.removeSubrange(index...(index + 1))
}
if let index = arguments.firstIndex(of: "--field"), index + 1 < arguments.count {
  requestedField = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
}

if let index = arguments.firstIndex(of: "--ledger"), index + 1 < arguments.count {
  ledgerPath = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
}
if let index = arguments.firstIndex(of: "--result-file"), index + 1 < arguments.count {
  resultFile = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
}

if let index = arguments.firstIndex(of: "--app-pid-file"), index + 1 < arguments.count {
  try? "\(getpid())\n".write(
    toFile: arguments[index + 1], atomically: true, encoding: .utf8)
  arguments.removeSubrange(index...(index + 1))
}

do {
  try run(arguments)
  finish(0)
} catch let failure as Failure {
  fail(failure.message)
} catch {
  fail("\(error)")
}
