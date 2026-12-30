import AppKit

@MainActor
enum AboutPanel {
  static func show() {
    let info = Bundle.main.infoDictionary
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationVersion: AppInfo.version(from: info),
      .version: AppInfo.build(from: info),
      .credits: credits(AppInfo.aboutLinks),
    ])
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
