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
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "login")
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

@MainActor
func performLoginItemToggle(_ service: LoginItemService) {
  let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "login")
  do {
    switch LaunchAtLogin.action(for: service.status) {
    case .register: try service.register()
    case .unregister: try service.unregister()
    case .openSettings: service.openSettings()
    }
  } catch {
    log.error("login item change failed: \(error.localizedDescription, privacy: .public)")
  }
}
