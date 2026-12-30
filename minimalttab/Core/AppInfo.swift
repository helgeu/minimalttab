import Foundation

struct AboutLink: Equatable {
  let title: String
  let url: URL
}

enum AppInfo {
  static func versionString(from info: [String: Any]?) -> String {
    (info?["CFBundleShortVersionString"] as? String).map { "v\($0)" } ?? "unknown"
  }

  static func version(from info: [String: Any]?) -> String {
    info?["CFBundleShortVersionString"] as? String ?? "unknown"
  }

  static func build(from info: [String: Any]?) -> String {
    info?["CFBundleVersion"] as? String ?? "unknown"
  }

  static let repositoryURL = URL(string: "https://github.com/helgeu/minimalttab")!

  static let aboutLinks: [AboutLink] = [
    AboutLink(title: "GitHub", url: repositoryURL),
    AboutLink(title: "Releases", url: repositoryURL.appendingPathComponent("releases")),
    AboutLink(title: "Issues", url: repositoryURL.appendingPathComponent("issues")),
    AboutLink(title: "MIT license", url: repositoryURL.appendingPathComponent("blob/main/LICENSE")),
  ]
}
