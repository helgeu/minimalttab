import CoreGraphics

/// Frame of the update dot inside the status item button. The button counts y from the top.
enum UpdateDotPlacement {
  static let size: CGFloat = 5
  static let offsetX: CGFloat = 6
  static let offsetY: CGFloat = 4

  /// The dot centre sits 6 pt right of and 4 pt below the button centre, so it fits
  /// both a 22 pt and a 24 pt menu bar.
  static func frame(inButtonOfSize button: CGSize) -> CGRect {
    CGRect(
      x: button.width / 2 + offsetX - size / 2, y: button.height / 2 + offsetY - size / 2,
      width: size, height: size)
  }
}
