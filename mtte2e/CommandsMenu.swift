import AppKit
import ApplicationServices
import Foundation

/// The first status item of the app with `pid`.
private func statusItemElement(pid: Int32) throws -> AXUIElement {
  let axApp = AXUIElementCreateApplication(pid)
  guard let bar: AXUIElement = axValue(axApp, "AXExtrasMenuBar"),
    let extras: [AXUIElement] = axValue(bar, kAXChildrenAttribute), let item = extras.first
  else { throw Failure(message: "no status item for pid \(pid)") }
  return item
}

/// Presses the status item. The press starts menu tracking; the call can report
/// cannotComplete although the menu opens.
private func pressStatusItem(_ item: AXUIElement) throws {
  let pressed = AXUIElementPerformAction(item, kAXPressAction as CFString)
  guard pressed == .success || pressed == .cannotComplete else {
    throw Failure(message: "could not press the status item (\(pressed.rawValue))")
  }
}

private func menuEntries(of item: AXUIElement) -> [AXUIElement] {
  let menus: [AXUIElement] = axValue(item, kAXChildrenAttribute) ?? []
  return menus.flatMap { axValue($0, kAXChildrenAttribute) ?? [] }
}

/// Presses the status item of `pid`, then the menu item with the given title.
private func pressMenuItem(pid: Int32, title: String) throws {
  let item = try statusItemElement(pid: pid)
  try pressStatusItem(item)
  var target: AXUIElement?
  for _ in 0..<20 where target == nil {
    usleep(50_000)
    target = menuEntries(of: item).first { (axValue($0, kAXTitleAttribute) as String?) == title }
  }
  guard let entry = target else { throw Failure(message: "menu item not found: \(title)") }
  let done = AXUIElementPerformAction(entry, kAXPressAction as CFString)
  guard done == .success || done == .cannotComplete else {
    throw Failure(message: "could not press \(title) (\(done.rawValue))")
  }
}

func runMenuItem(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid, let title = args.first else {
    throw Failure(message: "usage: menu-item <title> --pid <pid>")
  }
  let gapMs = optionValue("--again-after-ms", in: args).flatMap { UInt32($0) }
  try pressMenuItem(pid: pid, title: title)
  if let gapMs {
    usleep(gapMs * 1000)
    try pressMenuItem(pid: pid, title: title)
  }
  emit(["pressed": title])
}

private func menuEntryLine(_ entry: AXUIElement) -> String? {
  let title: String = axValue(entry, kAXTitleAttribute) ?? ""
  guard !title.isEmpty else { return nil }
  return "\(title)=\((axValue(entry, kAXEnabledAttribute) as Bool?) ?? false)"
}

/// Opens the status menu of `--pid` and lists "title=enabled" for each item, then closes the menu.
func runMenuState(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid else { throw Failure(message: "usage: menu-state --pid <pid>") }
  let item = try statusItemElement(pid: pid)
  try pressStatusItem(item)
  var lines: [String] = []
  for _ in 0..<20 where lines.isEmpty {
    usleep(50_000)
    lines = menuEntries(of: item).compactMap(menuEntryLine)
  }
  for menu in (axValue(item, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
    _ = AXUIElementPerformAction(menu, "AXCancel" as CFString)
  }
  emit(["items": lines.joined(separator: "|")])
}

/// Size and position of the status item of `--pid`, for the smoke check.
func runStatusItem(_ args: [String]) throws {
  try requireTrusted()
  guard let pid = requestedPid else { throw Failure(message: "usage: status-item --pid <pid>") }
  let item = try statusItemElement(pid: pid)
  var size = CGSize.zero
  var origin = CGPoint.zero
  if let value: AXValue = axValue(item, kAXSizeAttribute) { AXValueGetValue(value, .cgSize, &size) }
  if let value: AXValue = axValue(item, kAXPositionAttribute) {
    AXValueGetValue(value, .cgPoint, &origin)
  }
  let screens = NSScreen.screens.map { screen -> CGRect in
    // AX uses top-left origin on the primary screen; convert AppKit frames.
    let top = NSScreen.screens[0].frame.maxY
    return CGRect(
      x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width,
      height: screen.frame.height)
  }
  let frame = CGRect(origin: origin, size: size)
  emit([
    "width": size.width, "height": size.height, "x": origin.x, "y": origin.y,
    "onScreen": screens.contains { $0.intersects(frame) },
  ])
}
