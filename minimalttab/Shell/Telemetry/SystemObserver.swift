/// Decorators for the permission monitor and the login item.
enum SystemObserver {
  static func permissionChanged(
    by sink: TelemetrySink, forward: @escaping @MainActor (PermissionState) -> Void
  ) -> @MainActor (PermissionState) -> Void {
    { state in
      sink.event(.permissionChanged(allowed: state == .allowed))
      forward(state)
    }
  }

  static func settingsOpenFailed(by sink: TelemetrySink) -> @MainActor () -> Void {
    { sink.event(.settingsOpenFailed) }
  }
}

/// Records a failed register or unregister, then throws the same error.
@MainActor
struct ObservedLoginItem: LoginItemService {
  let inner: LoginItemService
  let sink: TelemetrySink

  var status: LoginItemStatus { inner.status }
  func register() throws { try record { try inner.register() } }
  func unregister() throws { try record { try inner.unregister() } }
  func openSettings() { inner.openSettings() }

  private func record(_ body: () throws -> Void) throws {
    do { try body() } catch {
      sink.event(.loginItemFailed(code: ErrorCode(error)))
      throw error
    }
  }
}
