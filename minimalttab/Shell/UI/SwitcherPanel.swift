import AppKit

/// Borderless panel that never takes focus. It shows a `PanelModel`.
@MainActor
final class SwitcherPanel {
  private static let rowHeight: CGFloat = 36
  private static let width: CGFloat = 520
  private static let padding: CGFloat = 10

  private let panel: NSPanel
  private let stack = NSStackView()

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
    let effect = NSVisualEffectView()
    effect.material = .hudWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 14
    effect.layer?.masksToBounds = true
    stack.orientation = .vertical
    stack.spacing = 2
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

  func show(_ model: PanelModel) {
    guard !model.rows.isEmpty else { return }
    render(model)
    let height = CGFloat(model.rows.count) * (Self.rowHeight + 2) + Self.padding * 2
    let screen = Self.screenWithMouse()
    let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let frame = NSRect(
      x: visible.midX - Self.width / 2, y: visible.midY - height / 2, width: Self.width,
      height: height)
    panel.setFrame(frame, display: true)
    panel.orderFrontRegardless()
  }

  func update(_ model: PanelModel) {
    guard panel.isVisible, !model.rows.isEmpty else { return }
    let frame = panel.frame
    let height = CGFloat(model.rows.count) * (Self.rowHeight + 2) + Self.padding * 2
    if abs(frame.height - height) > 0.5 {
      panel.setFrame(
        NSRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height),
        display: true)
    }
    render(model)
  }

  func hide() {
    panel.orderOut(nil)
  }

  private func render(_ model: PanelModel) {
    for old in stack.arrangedSubviews {
      stack.removeArrangedSubview(old)
      old.removeFromSuperview()
    }
    for row in model.rows.map(Self.rowView) {
      stack.addArrangedSubview(row)
      row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
  }

  private static func rowView(_ row: PanelRow) -> NSView {
    let view = NSView()
    view.wantsLayer = true
    view.layer?.cornerRadius = 8
    view.layer?.backgroundColor =
      row.isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor : nil
    view.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true

    let icon = NSImageView(
      image: NSRunningApplication(processIdentifier: row.pid)?.icon ?? NSImage())
    icon.imageScaling = .scaleProportionallyUpOrDown
    let suffix = row.isMinimized ? " (minimized)" : row.isAppHidden ? " (hidden)" : ""
    let label = NSTextField(labelWithString: row.title + suffix)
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

  private static func screenWithMouse() -> NSScreen? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
  }
}
