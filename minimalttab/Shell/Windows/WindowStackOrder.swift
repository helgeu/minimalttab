import CoreGraphics
import Foundation

enum WindowStackOrder {
  /// Window numbers of the on-screen, layer 0 windows of the current Space,
  /// front to back. The list needs no Screen Recording permission: it reads
  /// only numbers and layers.
  static func onScreenFrontToBack() -> [UInt32] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return list.compactMap { entry in
      guard (entry[kCGWindowLayer as String] as? Int) == 0,
        let number = entry[kCGWindowNumber as String] as? UInt32
      else { return nil }
      return number
    }
  }
}
