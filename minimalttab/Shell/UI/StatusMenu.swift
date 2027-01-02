import AppKit

/// What the status menu shows.
struct StatusMenuContent {
  let version: String
  let permission: PermissionState
  let loginStatus: LoginItemStatus
  let displayEntries: [DisplayMenuEntry]
  let canForgetSetups: Bool
  let showAppsWithoutWindows: Bool
  let updateItems: [UpdateMenuItem]
  let copyDiagnosticsState: CopyDiagnosticsState
}

/// The object and the selectors that the menu items call.
struct StatusMenuActions {
  let target: AnyObject
  let showAbout: Selector
  let checkForUpdates: Selector
  let toggleAutomaticChecks: Selector
  let copyDiagnostics: Selector
  let openSettings: Selector
  let toggleLogin: Selector
  let chooseDisplay: Selector
  let forgetSetups: Selector
  let toggleAppsWithoutWindows: Selector
}

@MainActor
func makeStatusMenu(_ content: StatusMenuContent, actions: StatusMenuActions) -> NSMenu {
  let menu = NSMenu()
  menu.autoenablesItems = false
  addHeaderItems(to: menu, content: content, actions: actions)
  addPermissionItems(to: menu, content: content, actions: actions)
  addDisplayItems(to: menu, content: content, actions: actions)
  addListItems(to: menu, content: content, actions: actions)
  addLoginItems(to: menu, content: content, actions: actions)
  menu.addItem(
    NSMenuItem(
      title: "Quit MinimAltTab",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"))
  return menu
}

@MainActor
private func addHeaderItems(
  to menu: NSMenu, content: StatusMenuContent, actions: StatusMenuActions
) {
  let target = actions.target
  let title = NSMenuItem(title: "MinimAltTab \(content.version)", action: nil, keyEquivalent: "")
  title.isEnabled = false
  menu.addItem(title)
  let about = NSMenuItem(title: "About MinimAltTab", action: actions.showAbout, keyEquivalent: "")
  about.target = target
  menu.addItem(about)
  for entry in content.updateItems {
    let action: Selector? =
      switch entry.action {
      case .checkForUpdates: actions.checkForUpdates
      case .toggleAutomaticChecks: actions.toggleAutomaticChecks
      case .none: nil
      }
    let item = NSMenuItem(title: entry.title, action: action, keyEquivalent: "")
    item.target = target
    item.isEnabled = entry.isEnabled
    item.state = entry.isChecked ? .on : .off
    menu.addItem(item)
  }
  let copy = NSMenuItem(title: "", action: actions.copyDiagnostics, keyEquivalent: "")
  copy.target = target
  copy.identifier = copyDiagnosticsID
  menu.addItem(copy)
  applyCopyDiagnostics(content.copyDiagnosticsState, to: menu)
  menu.addItem(.separator())
}

@MainActor
private func addPermissionItems(
  to menu: NSMenu, content: StatusMenuContent, actions: StatusMenuActions
) {
  let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  status.isEnabled = false
  status.identifier = permissionStatusID
  menu.addItem(status)
  let open = NSMenuItem(title: "", action: actions.openSettings, keyEquivalent: "")
  open.target = actions.target
  open.identifier = openSettingsID
  menu.addItem(open)
  applyPermission(content.permission, to: menu)
  menu.addItem(.separator())
}

@MainActor
private func addDisplayItems(
  to menu: NSMenu, content: StatusMenuContent, actions: StatusMenuActions
) {
  let target = actions.target
  let displays = NSMenuItem(title: PanelDisplay.menuTitle, action: nil, keyEquivalent: "")
  let submenu = NSMenu(title: PanelDisplay.menuTitle)
  submenu.autoenablesItems = false
  for entry in content.displayEntries {
    let item = NSMenuItem(title: entry.title, action: actions.chooseDisplay, keyEquivalent: "")
    item.target = target
    item.representedObject = entry.choice.stored
    item.state = entry.isChecked ? .on : .off
    submenu.addItem(item)
  }
  submenu.addItem(.separator())
  let forget = NSMenuItem(
    title: PanelDisplay.forgetTitle, action: actions.forgetSetups, keyEquivalent: "")
  forget.target = target
  forget.isEnabled = content.canForgetSetups
  submenu.addItem(forget)
  displays.submenu = submenu
  menu.addItem(displays)
}

@MainActor
private func addListItems(
  to menu: NSMenu, content: StatusMenuContent, actions: StatusMenuActions
) {
  let apps = NSMenuItem(
    title: AppsWithoutWindows.menuTitle, action: actions.toggleAppsWithoutWindows,
    keyEquivalent: "")
  apps.target = actions.target
  apps.state = content.showAppsWithoutWindows ? .on : .off
  menu.addItem(apps)
  menu.addItem(.separator())
}

@MainActor
private func addLoginItems(
  to menu: NSMenu, content: StatusMenuContent, actions: StatusMenuActions
) {
  let login = NSMenuItem(title: LaunchAtLogin.title, action: actions.toggleLogin, keyEquivalent: "")
  login.target = actions.target
  login.identifier = loginItemID
  menu.addItem(login)
  let note = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  note.isEnabled = false
  note.identifier = loginNoteID
  menu.addItem(note)
  applyLoginStatus(content.loginStatus, to: menu)
  menu.addItem(.separator())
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
