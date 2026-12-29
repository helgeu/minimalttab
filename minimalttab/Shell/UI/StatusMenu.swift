import AppKit

@MainActor
func makeStatusMenu(
  version: String, permission: PermissionState, loginStatus: LoginItemStatus,
  target: AnyObject, openSettings: Selector, toggleLogin: Selector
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
  let login = NSMenuItem(title: LaunchAtLogin.title, action: toggleLogin, keyEquivalent: "")
  login.target = target
  login.state = LaunchAtLogin.isChecked(for: loginStatus) ? .on : .off
  menu.addItem(login)
  if let message = LaunchAtLogin.message(for: loginStatus) {
    let note = NSMenuItem(title: message, action: nil, keyEquivalent: "")
    note.isEnabled = false
    menu.addItem(note)
  }
  menu.addItem(.separator())
  menu.addItem(
    NSMenuItem(
      title: "Quit MinimAltTab",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"))
  return menu
}
