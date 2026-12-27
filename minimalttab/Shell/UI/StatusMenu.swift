import AppKit

@MainActor
func makeStatusMenu(version: String) -> NSMenu {
  let menu = NSMenu()
  let title = NSMenuItem(title: "minimalttab \(version)", action: nil, keyEquivalent: "")
  title.isEnabled = false
  menu.addItem(title)
  menu.addItem(.separator())
  menu.addItem(
    NSMenuItem(
      title: "Quit minimalttab",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"))
  return menu
}
