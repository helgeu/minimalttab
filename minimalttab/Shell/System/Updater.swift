import Foundation
import Sparkle

/// Owns the Sparkle updater. It starts only when `UpdatePolicy` says `.enabled`.
/// It is the user driver delegate for gentle reminders, because a menu bar app has no
/// window that Sparkle can use to show a scheduled update
/// (https://sparkle-project.org/documentation/gentle-reminders/).
@MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate {
  let policy: UpdatePolicy
  var onChange: () -> Void = {}
  // Implicitly unwrapped: the controller needs `self` as user driver delegate, so it exists
  // only after `super.init()`. `init` sets it before anything else can read it.
  private var controller: SPUStandardUpdaterController!
  private var reminder = UpdateReminder()
  private var canCheckObservation: NSKeyValueObservation?

  init(
    sink: TelemetrySink, bundleID: String? = Bundle.main.bundleIdentifier,
    info: [String: Any]? = Bundle.main.infoDictionary, flavour: BuildFlavour = .current
  ) {
    policy = UpdatePolicy.decide(
      bundleID: bundleID,
      feedURL: info?["SUFeedURL"] as? String,
      publicKey: info?["SUPublicEDKey"] as? String,
      flavour: flavour)
    super.init()
    controller = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
    switch policy {
    case .enabled:
      controller.startUpdater()
      canCheckObservation = controller.updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.onChange() }
      }
    case .disabled(let reason): sink.event(.updateDisabled(reason: reason))
    }
  }

  var menuState: UpdateMenuState {
    UpdateMenuState.make(
      UpdateMenuInput(
        policy: policy,
        canCheck: controller.updater.canCheckForUpdates,
        automaticChecks: policy == .enabled && controller.updater.automaticallyChecksForUpdates,
        availableVersion: reminder.version))
  }

  func checkForUpdates() {
    guard policy == .enabled else { return }
    controller.checkForUpdates(nil)
  }

  func toggleAutomaticChecks() {
    guard policy == .enabled else { return }
    controller.updater.automaticallyChecksForUpdates.toggle()
    onChange()
  }

  // Sparkle calls the delegate on the main thread.
  nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

  nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool {
    immediateFocus
  }

  nonisolated func standardUserDriverWillHandleShowingUpdate(
    _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    let version = update.displayVersionString
    let userInitiated = state.userInitiated
    MainActor.assumeIsolated {
      reminder.updateFound(
        version: version, userInitiated: userInitiated, driverShowsIt: handleShowingUpdate)
      onChange()
    }
  }

  nonisolated func standardUserDriverWillFinishUpdateSession() {
    MainActor.assumeIsolated {
      reminder.sessionFinished()
      onChange()
    }
  }
}
