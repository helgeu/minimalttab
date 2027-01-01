import AppKit
import ApplicationServices
import Foundation

func runTrusted(_ args: [String]) {
  let trusted = AXIsProcessTrusted()
  emit(["trusted": trusted])
  if !trusted { finish(1) }
}

func runFixture(_ args: [String]) throws {
  guard let action = args.first else { throw Failure(message: "usage: fixture <action> [title]") }
  var info = ["action": action]
  if args.count > 1 { info["title"] = args[1] }
  if let pid = requestedPid { info["pid"] = String(pid) }
  DistributedNotificationCenter.default().postNotificationName(
    fixtureCommandName, object: nil, userInfo: info,
    deliverImmediately: true)
  emit(info)
}

func runModifiers(_ args: [String]) {
  let state = CGEventSource.flagsState(.hidSystemState)
  emit([
    "option": state.contains(.maskAlternate), "shift": state.contains(.maskShift),
    "command": state.contains(.maskCommand), "control": state.contains(.maskControl),
  ])
}

func runKeys(_ args: [String]) throws {
  let request = try KeySpec.parseArguments(args).mapError { Failure(message: $0.message) }.get()
  let events = try KeySpec.parse(request.tokens).mapError { Failure(message: $0.message) }.get()
  try requireTrusted()
  let startPid = frontPid()
  guard startPid == request.expectFrontPid else {
    let front = startPid.map(String.init) ?? "none"
    let expected = request.expectFrontPid
    throw Failure(
      message: "refusing to post keys: frontmost pid is \(front), expected \(expected)")
  }
  let poster = KeyPoster()
  let sources = installSignalHandlers(poster)
  defer {
    for source in sources { source.cancel() }
  }
  try poster.run(events, delayMs: request.delayMs, expectFrontPid: request.expectFrontPid)
  emit(["keys": request.tokens])
}

func runDumpWindow(_ args: [String]) throws {
  guard let pid = requestedPid, let title = args.first else {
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
}

func runFront(_ args: [String]) throws {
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
}

func runInputCounts(_ args: [String]) {
  let now = inputCounts()
  emit(["csv": "\(now.keyDowns),\(now.mouseDowns),\(now.scrolls)"])
}

/// Judges a failed check. `--allowed <pid,...>` are the run's own processes; `--baseline k,m,s`
/// is `input-counts` at scenario start; `--ledger` lists the key-downs that the harness posted.
func runInterference(_ args: [String]) throws {
  try requireTrusted()
  func list(_ name: String) -> [Int] {
    optionValue(name, in: args).map { $0.split(separator: ",").compactMap { Int($0) } } ?? []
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
}
