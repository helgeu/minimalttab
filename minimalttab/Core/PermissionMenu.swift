/// What the two permission items of the status menu show. The shell applies it to the
/// existing items, so the menu object stays the same while it is open.
struct PermissionMenuItems: Equatable, Sendable {
  let statusTitle: String
  let openSettingsTitle: String
  /// The open-settings item is shown and enabled only while the permission is missing.
  let openSettingsVisible: Bool

  init(state: PermissionState, pane: PermissionPane) {
    statusTitle = Permission.statusTitle(for: state, pane: pane)
    openSettingsTitle = Permission.openSettingsTitle(pane: pane)
    openSettingsVisible = Permission.showsOpenSettings(for: state)
  }
}
