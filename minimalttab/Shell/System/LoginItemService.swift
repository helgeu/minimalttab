import ServiceManagement
import os

@MainActor
protocol LoginItemService {
  var status: LoginItemStatus { get }
  func register() throws
  func unregister() throws
  func openSettings()
}

struct MainAppLoginItem: LoginItemService {
  private var service: SMAppService { .mainApp }

  var status: LoginItemStatus {
    switch service.status {
    case .notRegistered: .notRegistered
    case .enabled: .enabled
    case .requiresApproval: .requiresApproval
    case .notFound: .notFound
    @unknown default: .notFound
    }
  }

  func register() throws { try service.register() }
  func unregister() throws { try service.unregister() }
  func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// Runs the toggle. Returns a plain-language message when the change fails.
@MainActor
func performLoginItemToggle(_ service: LoginItemService) -> String? {
  let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "login")
  let action = LaunchAtLogin.action(for: service.status)
  do {
    switch action {
    case .register: try service.register()
    case .unregister: try service.unregister()
    case .openSettings: service.openSettings()
    }
    return nil
  } catch {
    log.error("login item change failed: \(error.localizedDescription, privacy: .public)")
    return LaunchAtLogin.errorMessage(for: action, detail: error.localizedDescription)
  }
}
