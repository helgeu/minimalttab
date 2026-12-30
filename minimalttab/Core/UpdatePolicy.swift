import Foundation

enum BuildFlavour: Equatable, Sendable {
  case debug
  case release

  static var current: BuildFlavour {
    #if DEBUG
      .debug
    #else
      .release
    #endif
  }
}

enum UpdateDisabledReason: String, CaseIterable, Sendable {
  case debugBuild = "debug_build"
  case noFeed = "no_feed"
  case noKey = "no_key"
}

enum UpdatePolicy: Equatable, Sendable {
  case enabled
  case disabled(UpdateDisabledReason)

  /// The updater runs only in a release build that has a feed URL and a public key.
  static func decide(
    bundleID: String?, feedURL: String?, publicKey: String?, flavour: BuildFlavour
  ) -> UpdatePolicy {
    if flavour == .debug || bundleID?.hasSuffix(".dev") == true { return .disabled(.debugBuild) }
    if isBlank(feedURL) { return .disabled(.noFeed) }
    if isBlank(publicKey) { return .disabled(.noKey) }
    return .enabled
  }

  private static func isBlank(_ text: String?) -> Bool {
    text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
  }
}
