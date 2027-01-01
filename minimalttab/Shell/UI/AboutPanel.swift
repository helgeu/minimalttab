import AppKit

@MainActor
enum AboutPanel {
  private static var restoreTask: Task<Void, Never>?

  /// A menu bar app is not active when its menu item fires. `activate()` is only a request
  /// (cooperative activation, macOS 14) and may land late or not at all, so the panel is
  /// also lifted above other apps' windows for a moment (`AboutPresentation.steps`).
  static func show() {
    let info = Bundle.main.infoDictionary
    var panel: NSWindow?
    for step in AboutPresentation.steps {
      switch step {
      case .requestActivation:
        NSApp.activate()
      case .orderFrontPanel:
        NSApp.orderFrontStandardAboutPanel(options: [
          .applicationVersion: AppInfo.version(from: info),
          .version: AppInfo.build(from: info),
          .credits: credits(AppInfo.aboutLinks),
        ])
        panel = aboutWindow()
      case .liftAboveOtherApps:
        // Without a panel there is nothing to lift. The restore of an earlier open must still run.
        guard let panel else { break }
        restoreTask?.cancel()
        panel.level = .floating
      case .makeKey:
        panel?.makeKeyAndOrderFront(nil)
      case .orderFrontRegardless:
        panel?.orderFrontRegardless()
      case .restoreLevel:
        guard let panel else { break }
        restoreTask = Task { @MainActor in
          try? await Task.sleep(for: .seconds(AboutPresentation.restoreDelay))
          guard !Task.isCancelled else { return }
          panel.level = .normal
        }
      }
    }
  }

  private static func aboutWindow() -> NSWindow? {
    let windows = NSApp.windows
    let candidates = windows.map {
      AboutWindowCandidate(
        className: String(describing: type(of: $0)), isVisible: $0.isVisible,
        isTitled: $0.styleMask.contains(.titled))
    }
    return AboutPresentation.pickPanel(from: candidates).map { windows[$0] }
  }

  static func credits(_ links: [AboutLink]) -> NSAttributedString {
    let text = NSMutableAttributedString()
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let base: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
      .foregroundColor: NSColor.labelColor,
      .paragraphStyle: paragraph,
    ]
    for (index, link) in links.enumerated() {
      if index > 0 { text.append(NSAttributedString(string: "  ·  ", attributes: base)) }
      var attributes = base
      attributes[.link] = link.url
      text.append(NSAttributedString(string: link.title, attributes: attributes))
    }
    return text
  }
}
