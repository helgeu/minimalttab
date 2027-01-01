// PRIVATE API: undocumented function, looked up with dlsym. mtt-bom.15 writes the full banner.
import ApplicationServices
import Darwin

/// The only file that uses the private function `_AXUIElementGetWindow`.
///
/// Signature (from the project decision in docs/PLAN.md):
/// `AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *windowID)`.
/// The code looks the symbol up with `dlsym` at run time. No link-time
/// dependency exists. When macOS has no such symbol, `of` returns nil for every
/// window. Callers then keep the cache order and nothing else changes.
enum WindowNumber {
  private typealias GetWindow =
    @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError

  private static let function: GetWindow? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
    else { return nil }
    return unsafeBitCast(symbol, to: GetWindow.self)
  }()

  /// True when the symbol exists on this macOS.
  static var isAvailable: Bool { function != nil }

  /// The window number (`kCGWindowNumber`) of an AX window, or nil.
  static func of(_ element: AXUIElement) -> UInt32? {
    guard let function else { return nil }
    var number: UInt32 = 0
    guard function(element, &number) == .success, number != 0 else { return nil }
    return number
  }
}
