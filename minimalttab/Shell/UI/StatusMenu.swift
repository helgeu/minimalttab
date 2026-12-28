import AppKit

@MainActor
func makeStatusMenu(
  version: String, permission: PermissionState, target: AnyObject, openSettings: Selector
) -> NSMenu {
  let menu = NSMenu()
  let title = NSMenuItem(title: "MinimAltTab \(version)", action: nil, keyEquivalent: "")
  title.isEnabled = false
  menu.addItem(title)
  menu.addItem(.separator())
  let status = NSMenuItem(
    title: Permission.statusTitle(for: permission), action: nil, keyEquivalent: "")
  status.isEnabled = false
  menu.addItem(status)
  if Permission.showsOpenSettings(for: permission) {
    let open = NSMenuItem(
      title: Permission.openSettingsTitle, action: openSettings, keyEquivalent: "")
    open.target = target
    menu.addItem(open)
  }
  menu.addItem(.separator())
  menu.addItem(
    NSMenuItem(
      title: "Quit MinimAltTab",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"))
  return menu
}
