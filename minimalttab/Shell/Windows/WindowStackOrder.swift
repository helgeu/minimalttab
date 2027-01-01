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

  /// Count of layer 0 windows of at least 50x50 points per pid, on any Space
  /// (the same filter as `mtte2e cg-windows`). Needs no Screen Recording permission.
  static func layerZeroCountsByPid() -> [Int32: Int] {
    guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
    else { return [:] }
    var counts: [Int32: Int] = [:]
    for entry in list where (entry[kCGWindowLayer as String] as? Int) == 0 {
      guard let pid = entry[kCGWindowOwnerPID as String] as? Int32,
        let bounds = entry[kCGWindowBounds as String] as? [String: Double],
        (bounds["Width"] ?? 0) >= 50, (bounds["Height"] ?? 0) >= 50
      else { continue }
      counts[pid, default: 0] += 1
    }
    return counts
  }

  /// Every row of the system window list, on any Space and in any layer. The caller filters
  /// (`HiddenWindowDemand.candidates`). It needs no Screen Recording permission: it reads
  /// only numbers, owners, layers and sizes.
  static func systemRows() -> [SystemWindowRow] {
    guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return list.compactMap { entry in
      guard let number = entry[kCGWindowNumber as String] as? UInt32,
        let pid = entry[kCGWindowOwnerPID as String] as? Int32,
        let layer = entry[kCGWindowLayer as String] as? Int,
        let bounds = entry[kCGWindowBounds as String] as? [String: Double]
      else { return nil }
      return SystemWindowRow(
        number: number, pid: pid, layer: layer, width: bounds["Width"] ?? 0,
        height: bounds["Height"] ?? 0)
    }
  }
}
