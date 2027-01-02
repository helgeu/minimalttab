import AppKit

/// Borderless panel that never takes focus. It shows a `PanelModel`.
@MainActor
final class SwitcherPanel {
  private static let rowHeight = CGFloat(PanelMetrics.rowHeight)
  private static let width: CGFloat = 520
  /// The frame to centre on when no screen is known.
  private static let fallbackVisibleFrame = NSRect(x: 0, y: 0, width: 1280, height: 800)
  private static let padding = CGFloat(PanelMetrics.padding)

  private let panel: NSPanel
  private let stack = NSStackView()
  private let icons = PanelIconCache()
  private var lastAnnouncedID: UInt64?

  init() {
    panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: true)
    panel.level = .popUpMenu
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.setAccessibilityLabel("MinimAltTab window switcher")
    panel.setAccessibilityRole(.window)
    panel.setAccessibilitySubrole(.floatingWindow)
    let effect = NSVisualEffectView()
    effect.material = .hudWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 14
    effect.layer?.masksToBounds = true
    stack.orientation = .vertical
    stack.spacing = CGFloat(PanelMetrics.rowSpacing)
    stack.translatesAutoresizingMaskIntoConstraints = false
    effect.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: Self.padding),
      stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -Self.padding),
      stack.topAnchor.constraint(equalTo: effect.topAnchor, constant: Self.padding),
      stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -Self.padding),
    ])
    panel.contentView = effect
  }

  func show(_ model: PanelModel, on screen: NSScreen?) {
    guard !model.rows.isEmpty else { return }
    render(model)
    let visible =
      (screen ?? NSScreen.screens.first)?.visibleFrame
      ?? Self.fallbackVisibleFrame
    let height = min(Self.height(of: model), visible.height)
    let frame = NSRect(
      x: visible.midX - Self.width / 2, y: visible.midY - height / 2, width: Self.width,
      height: height)
    panel.setFrame(frame, display: true)
    panel.orderFrontRegardless()
    announce(model, opening: true)
  }

  func update(_ model: PanelModel) {
    guard panel.isVisible, !model.rows.isEmpty else { return }
    let frame = panel.frame
    let visible = panel.screen?.visibleFrame.height ?? .greatestFiniteMagnitude
    let height = min(Self.height(of: model), visible)
    if abs(frame.height - height) > 0.5 {
      panel.setFrame(
        NSRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height),
        display: true)
    }
    render(model)
    announce(model, opening: false)
  }

  private func announce(_ model: PanelModel, opening: Bool) {
    guard NSWorkspace.shared.isVoiceOverEnabled,
      let text = PanelAnnouncement.text(
        for: model, opening: opening, lastSelectedID: lastAnnouncedID)
    else { return }
    lastAnnouncedID = model.rows.first(where: \.isSelected)?.id
    NSAccessibility.post(
      element: panel, notification: .announcementRequested,
      userInfo: [
        .announcement: text,
        .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
  }

  private static func height(of model: PanelModel) -> CGFloat {
    let indicators = (model.above > 0 ? 1 : 0) + (model.below > 0 ? 1 : 0)
    return CGFloat(PanelMetrics.height(rows: model.rows.count, indicators: indicators))
  }

  func hide() {
    panel.orderOut(nil)
    lastAnnouncedID = nil
  }

  private func render(_ model: PanelModel) {
    for old in stack.arrangedSubviews {
      stack.removeArrangedSubview(old)
      old.removeFromSuperview()
    }
    var views = model.rows.map { Self.rowView($0, icons: icons) }
    if model.above > 0 { views.insert(Self.indicatorView("↑ \(model.above) more"), at: 0) }
    if model.below > 0 { views.append(Self.indicatorView("↓ \(model.below) more")) }
    for row in views {
      stack.addArrangedSubview(row)
      row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
  }

  private static func indicatorView(_ text: String) -> NSView {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: 12)
    label.textColor = .secondaryLabelColor
    label.alignment = .center
    label.heightAnchor.constraint(equalToConstant: CGFloat(PanelMetrics.indicatorHeight))
      .isActive = true
    return label
  }

  private static func rowView(_ row: PanelRow, icons: PanelIconCache) -> NSView {
    let view = NSView()
    view.wantsLayer = true
    view.layer?.cornerRadius = 8
    view.layer?.backgroundColor =
      row.isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor : nil
    view.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.staticText)
    view.setAccessibilityLabel(PanelAnnouncement.rowLabel(row))
    view.setAccessibilitySelected(row.isSelected)

    let icon = NSImageView(image: icons.icon(for: row))
    icon.setAccessibilityElement(false)
    icon.imageScaling = .scaleProportionallyUpOrDown
    let suffix = row.isMinimized ? " (minimized)" : row.isAppHidden ? " (hidden)" : ""
    let label = NSTextField(labelWithString: row.title + suffix)
    label.setAccessibilityElement(false)
    label.lineBreakMode = .byTruncatingTail
    label.font = .systemFont(ofSize: 14)
    label.textColor = row.isSelected ? .white : .labelColor
    for child in [icon, label] {
      child.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(child)
    }
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
      icon.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 26),
      icon.heightAnchor.constraint(equalToConstant: 26),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
      label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    return view
  }
}
