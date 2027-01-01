import Foundation
import Sparkle

/// Owns the Sparkle updater. It starts only when `UpdatePolicy` says `.enabled`.
/// It is the user driver delegate for gentle reminders, because a menu bar app has no
/// window that Sparkle can use to show a scheduled update
/// (https://sparkle-project.org/documentation/gentle-reminders/).
@MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate, SPUUpdaterDelegate {
  #if DEBUG
    /// Debug only: a user default (also a launch argument `-MTTUpdateFeedURL <url>`) replaces the feed.
    nonisolated static let feedOverrideKey = "MTTUpdateFeedURL"
  #endif

  let policy: UpdatePolicy
  private nonisolated let sink: TelemetrySink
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
    let feedOverride = Self.debugFeedOverride()
    let feedURL = feedOverride ?? info?["SUFeedURL"] as? String
    let debugFeedOverride = feedOverride != nil
    policy = UpdatePolicy.decide(
      bundleID: bundleID, feedURL: feedURL, publicKey: info?["SUPublicEDKey"] as? String,
      flavour: flavour, debugFeedOverride: debugFeedOverride)
    self.sink = sink
    super.init()
    controller = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    switch policy {
    case .enabled:
      if debugFeedOverride {
        // A test run never asks the opt-in question and never checks by itself.
        controller.updater.automaticallyChecksForUpdates = false
      }
      controller.startUpdater()
      canCheckObservation = controller.updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
        MainActor.assumeIsolated { self?.onChange() }
      }
    case .disabled(let reason): sink.event(.updateDisabled(reason: reason))
    }
  }

  /// The test feed of a Debug build. A Release build has no such override and always gives nil.
  private static func debugFeedOverride() -> String? {
    #if DEBUG
      guard let value = UserDefaults.standard.string(forKey: feedOverrideKey), !value.isEmpty
      else { return nil }
      return value
    #else
      return nil
    #endif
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

  #if DEBUG
    /// Asks the feed for an update without showing any UI (the `--probe-update` run).
    func probe() {
      guard policy == .enabled else { return }
      controller.updater.checkForUpdateInformation()
    }

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
      UserDefaults.standard.string(forKey: Self.feedOverrideKey)
    }
  #endif

  func toggleAutomaticChecks() {
    guard policy == .enabled else { return }
    controller.updater.automaticallyChecksForUpdates.toggle()
    onChange()
  }

  // Sparkle calls the delegates on the main thread.
  nonisolated func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
    sink.event(.updateCheck)
  }

  nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    sink.event(.updateFound(version: AppVersion(item.displayVersionString)))
  }

  nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
    sink.event(.updateNone)
  }

  nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
    // Sparkle also ends a check that found nothing with this call (`SUError.noUpdateError`).
    let ns = error as NSError
    if ns.domain == SUSparkleErrorDomain && ns.code == Int(SUError.noUpdateError.rawValue) {
      return
    }
    sink.event(.updateFailed(code: ErrorCode(error)))
  }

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
