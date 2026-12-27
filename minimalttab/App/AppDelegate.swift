import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "app")
  private var statusItem: NSStatusItem?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "minimalttab")
    item.menu = makeStatusMenu(version: AppInfo.versionString(from: Bundle.main.infoDictionary))
    statusItem = item
    Self.log.info("status item installed")
  }
}
