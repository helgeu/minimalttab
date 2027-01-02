import XCTest

@testable import minimalttab

final class PanelIconCacheTests: XCTestCase {
  func testFallbackSymbolHasAccessibilityDescription() {
    let image = PanelIconCache.make(.symbol)
    XCTAssertEqual(image?.accessibilityDescription, "Window")
  }
}
