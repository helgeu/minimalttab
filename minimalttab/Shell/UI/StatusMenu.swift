import AppKit

@MainActor
func makeStatusMenu(
  version: String, permission: PermissionState, loginStatus: LoginItemStatus,
  displayEntries: [DisplayMenuEntry], canForgetSetups: Bool, updateItems: [UpdateMenuItem],
  copyDiagnosticsState: CopyDiagnosticsState,
  target: AnyObject, showAbout: Selector, checkForUpdates: Selector,
  toggleAutomaticChecks: Selector, copyDiagnostics: Selector,
  openSettings: Selector, toggleLogin: Selector,
  chooseDisplay: Selector, forgetSetups: Selector
) -> NSMenu {
  let menu = NSMenu()
  menu.autoenablesItems = false
  let title = NSMenuItem(title: "MinimAltTab \(version)", action: nil, keyEquivalent: "")
  title.isEnabled = false
  menu.addItem(title)
  let about = NSMenuItem(title: "About MinimAltTab", action: showAbout, keyEquivalent: "")
  about.target = target
  menu.addItem(about)
  for entry in updateItems {
    let action: Selector? =
      switch entry.action {
      case .checkForUpdates: checkForUpdates
      case .toggleAutomaticChecks: toggleAutomaticChecks
      case .none: nil
      }
    let item = NSMenuItem(title: entry.title, action: action, keyEquivalent: "")
    item.target = target
    item.isEnabled = entry.isEnabled
    item.state = entry.isChecked ? .on : .off
    menu.addItem(item)
  }
  let copy = NSMenuItem(title: "", action: copyDiagnostics, keyEquivalent: "")
  copy.target = target
  copy.identifier = copyDiagnosticsID
  menu.addItem(copy)
  applyCopyDiagnostics(copyDiagnosticsState, to: menu)
  menu.addItem(.separator())
  let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  status.isEnabled = false
  status.identifier = permissionStatusID
  menu.addItem(status)
  let open = NSMenuItem(title: "", action: openSettings, keyEquivalent: "")
  open.target = target
  open.identifier = openSettingsID
  menu.addItem(open)
  applyPermission(permission, to: menu)
  menu.addItem(.separator())
  let displays = NSMenuItem(title: PanelDisplay.menuTitle, action: nil, keyEquivalent: "")
  let submenu = NSMenu(title: PanelDisplay.menuTitle)
  submenu.autoenablesItems = false
  for entry in displayEntries {
    let item = NSMenuItem(title: entry.title, action: chooseDisplay, keyEquivalent: "")
    item.target = target
    item.representedObject = entry.choice.stored
    item.state = entry.isChecked ? .on : .off
    submenu.addItem(item)
  }
  submenu.addItem(.separator())
  let forget = NSMenuItem(title: PanelDisplay.forgetTitle, action: forgetSetups, keyEquivalent: "")
  forget.target = target
  forget.isEnabled = canForgetSetups
  submenu.addItem(forget)
  displays.submenu = submenu
  menu.addItem(displays)
  menu.addItem(.separator())
  let login = NSMenuItem(title: LaunchAtLogin.title, action: toggleLogin, keyEquivalent: "")
  login.target = target
  login.identifier = loginItemID
  menu.addItem(login)
  let note = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  note.isEnabled = false
  note.identifier = loginNoteID
  menu.addItem(note)
  applyLoginStatus(loginStatus, to: menu)
  menu.addItem(.separator())
  menu.addItem(
    NSMenuItem(
      title: "Quit MinimAltTab",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"))
  return menu
}

private let permissionStatusID = NSUserInterfaceItemIdentifier("permissionStatus")
private let openSettingsID = NSUserInterfaceItemIdentifier("openPermissionSettings")
private let loginItemID = NSUserInterfaceItemIdentifier("launchAtLogin")
private let loginNoteID = NSUserInterfaceItemIdentifier("launchAtLoginNote")
private let copyDiagnosticsID = NSUserInterfaceItemIdentifier("copyDiagnostics")

/// Changes the Copy Diagnostics item of an existing menu in place. Safe while the menu is open.
@MainActor
func applyCopyDiagnostics(_ state: CopyDiagnosticsState, to menu: NSMenu) {
  guard let item = menu.items.first(where: { $0.identifier == copyDiagnosticsID }) else { return }
  item.title = state.title
  item.isEnabled = state.isEnabled
}

@MainActor
func applyLoginStatus(_ status: LoginItemStatus, to menu: NSMenu) {
  menu.items.first { $0.identifier == loginItemID }?.state =
    LaunchAtLogin.isChecked(for: status) ? .on : .off
  guard let note = menu.items.first(where: { $0.identifier == loginNoteID }) else { return }
  let message = LaunchAtLogin.message(for: status)
  note.title = message ?? ""
  note.isHidden = message == nil
}

/// Changes the permission items of an existing menu in place. Safe while the menu is open.
@MainActor
func applyPermission(_ state: PermissionState, to menu: NSMenu) {
  let items = PermissionMenuItems(state: state, pane: .current)
  if let status = menu.items.first(where: { $0.identifier == permissionStatusID }) {
    status.title = items.statusTitle
  }
  if let open = menu.items.first(where: { $0.identifier == openSettingsID }) {
    open.title = items.openSettingsTitle
    open.isHidden = !items.openSettingsVisible
    open.isEnabled = items.openSettingsVisible
  }
}
