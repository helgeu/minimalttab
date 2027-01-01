import AppKit
import ApplicationServices
import Foundation

/// The arguments that both probes share: `--pid P --gate DIR` and the plain arguments.
private struct ProbeArguments {
  let pid: Int32
  let gate: String
  let plain: [String]

  init(_ args: [String], usage: String) throws {
    guard let pid = requestedPid, let gateIndex = args.firstIndex(of: "--gate"),
      gateIndex + 1 < args.count
    else { throw Failure(message: usage) }
    self.pid = pid
    gate = args[gateIndex + 1]
    plain = args.enumerated().filter { $0.offset != gateIndex && $0.offset != gateIndex + 1 }
      .map(\.element)
  }
}

private func postFixtureCommand(_ action: String, title: String, pid: Int32) {
  DistributedNotificationCenter.default().postNotificationName(
    fixtureCommandName, object: nil,
    userInfo: ["action": action, "title": title, "pid": String(pid)],
    deliverImmediately: true)
}

private func jsonLine(_ object: [String: Any]) -> String? {
  guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
  else { return nil }
  return String(data: data, encoding: .utf8)
}

/// Holds the AX elements of fixture windows, puts some in full screen (each on its own Space),
/// and reads the held elements again. Phases pause on gate files so the script can look
/// at MinimAltTab in between: the probe writes `<gate>/phaseN` and waits for `<gate>/goN`.
/// Usage: offspace-probe --pid P --gate DIR <fullscreenTitles> <closeTitle>
func offspaceProbe(_ args: [String]) throws {
  try requireTrusted()
  let parsed = try ProbeArguments(
    args, usage: "usage: offspace-probe --pid P --gate DIR <titles> <closeTitle>")
  guard parsed.plain.count == 2 else { throw Failure(message: "need <titles> and <closeTitle>") }
  let fullTitles = parsed.plain[0].split(separator: ",").map(String.init)
  let probe = OffspaceProbe(
    pid: parsed.pid, gate: parsed.gate, fullTitles: fullTitles, closeTitle: parsed.plain[1])
  try probe.run()
}

private struct OffspaceProbe {
  let pid: Int32
  let gate: String
  let fullTitles: [String]
  let closeTitle: String
  let held: [(title: String, element: AXUIElement)]

  init(pid: Int32, gate: String, fullTitles: [String], closeTitle: String) {
    self.pid = pid
    self.gate = gate
    self.fullTitles = fullTitles
    self.closeTitle = closeTitle
    held = axWindows(pid: pid).map { ((axValue($0, kAXTitleAttribute) as String?) ?? "", $0) }
  }

  private func report(_ phase: String) -> [String: Any] {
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

  private func output(_ object: [String: Any]) {
    if let text = jsonLine(object) {
      print(text)
      fflush(stdout)
    }
  }

  private func gateWait(_ number: Int) throws {
    try? FileManager.default.createDirectory(atPath: gate, withIntermediateDirectories: true)
    try "x".write(toFile: "\(gate)/phase\(number)", atomically: true, encoding: .utf8)
    for _ in 0..<300 {
      if FileManager.default.fileExists(atPath: "\(gate)/go\(number)") { return }
      usleep(100_000)
    }
    throw Failure(message: "gate go\(number) timed out")
  }

  /// Raises the first full-screen window through the held element and reads the focus back.
  private func raiseHeld(_ target: (title: String, element: AXUIElement)) {
    let raise = AXUIElementPerformAction(target.element, kAXRaiseAction as CFString)
    let main = AXUIElementSetAttributeValue(
      target.element, kAXMainAttribute as CFString, kCFBooleanTrue)
    sleep(3)
    let appElement = AXUIElementCreateApplication(pid)
    var focused: CFTypeRef?
    let focusCode = AXUIElementCopyAttributeValue(
      appElement, kAXFocusedWindowAttribute as CFString, &focused)
    let focusedTitle = focused.flatMap { raw -> String? in
      guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
      return axValue(unsafeDowncast(raw, to: AXUIElement.self), kAXTitleAttribute)
    }
    output([
      "phase": "after-raise-of-held-\(target.title)", "raiseCode": Int(raise.rawValue),
      "mainCode": Int(main.rawValue), "focusedCode": Int(focusCode.rawValue),
      "focusedTitle": focusedTitle ?? "-",
    ])
  }

  func run() throws {
    output(report("before"))
    try gateWait(0)
    for title in fullTitles {
      postFixtureCommand("fullscreen", title: title, pid: pid)
      sleep(4)
    }
    output(report("after-fullscreen"))
    try gateWait(1)
    if let target = held.first(where: { $0.title == fullTitles[0] }) { raiseHeld(target) }
    postFixtureCommand("close", title: closeTitle, pid: pid)
    sleep(3)
    output(report("after-close"))
    try gateWait(2)
  }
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
  let parsed = try ProbeArguments(
    args, usage: "usage: fullscreen-exit-probe --pid P --gate DIR <titles>")
  guard parsed.plain.count == 1 else { throw Failure(message: "need <titlesInEntryOrder>") }
  let entered = parsed.plain[0].split(separator: ",").map(String.init)
  let probe = FullscreenExitProbe(pid: parsed.pid, gate: parsed.gate, entered: entered)
  try probe.run()
}

private struct FullscreenExitProbe {
  let pid: Int32
  let gate: String
  let entered: [String]
  let held: [String: AXUIElement]

  init(pid: Int32, gate: String, entered: [String]) {
    self.pid = pid
    self.gate = gate
    self.entered = entered
    var held: [String: AXUIElement] = [:]
    for element in axWindows(pid: pid) {
      if let title: String = axValue(element, kAXTitleAttribute) { held[title] = element }
    }
    self.held = held
  }

  private func line(_ object: [String: Any]) {
    guard let text = jsonLine(object) else { return }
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

  private func gateStep(_ name: String, wait: String?) throws {
    try? FileManager.default.createDirectory(atPath: gate, withIntermediateDirectories: true)
    try "x".write(toFile: "\(gate)/\(name)", atomically: true, encoding: .utf8)
    guard let wait else { return }
    for _ in 0..<1200 {
      if FileManager.default.fileExists(atPath: "\(gate)/\(wait)") { return }
      usleep(100_000)
    }
    throw Failure(message: "gate \(wait) timed out")
  }

  private func fullScreenState(_ element: AXUIElement) -> (code: Int, value: Bool?) {
    var value: CFTypeRef?
    let code = AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &value)
    return (Int(code.rawValue), value as? Bool)
  }

  /// Writes `<gate>/state-<title>` for each entered window: true, false or unknown.
  private func recordStartStates() throws {
    for title in entered {
      guard let element = held[title] else { continue }
      let state = fullScreenState(element)
      let stateText = state.value.map { $0 ? "true" : "false" } ?? "unknown"
      try stateText.write(toFile: "\(gate)/state-\(title)", atomically: true, encoding: .utf8)
      line([
        "phase": "before-exit", "title": title, "readCode": state.code, "fullScreen": stateText,
      ])
    }
  }

  /// Leaves full screen by AX write. Returns the state that each window reads afterwards.
  private func exitByAX() -> [String: Bool?] {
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
    return states
  }

  func run() throws {
    for title in entered where held[title] == nil {
      throw Failure(message: "no AX window titled \(title) before full screen")
    }
    line(["phase": "held", "titles": held.keys.sorted()])
    try gateStep("phase0", wait: "go0")
    try recordStartStates()
    try gateStep("phase1", wait: "go1")
    let states = exitByAX()
    for title in FullScreenExit.needsToggle(entered: entered, stillFullScreen: states) {
      postFixtureCommand("fullscreen", title: title, pid: pid)
      sleep(3)
      line(["phase": "toggle-fallback", "title": title])
    }
    try gateStep("phase2", wait: "go2")
  }
}
