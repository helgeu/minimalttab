import Foundation
import Sparkle

/// Owns the Sparkle updater. It starts only when `UpdatePolicy` says `.enabled`.
@MainActor
final class Updater {
  private let controller: SPUStandardUpdaterController

  init(sink: TelemetrySink, info: [String: Any]? = Bundle.main.infoDictionary) {
    controller = SPUStandardUpdaterController(
      startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    let policy = UpdatePolicy.decide(
      bundleID: Bundle.main.bundleIdentifier,
      feedURL: info?["SUFeedURL"] as? String,
      publicKey: info?["SUPublicEDKey"] as? String,
      flavour: .current)
    switch policy {
    case .enabled: controller.startUpdater()
    case .disabled(let reason): sink.event(.updateDisabled(reason: reason))
    }
  }
}
