#if DEBUG
  import XCTest

  @testable import minimalttab

  @MainActor
  final class NoFocusTests: XCTestCase {
    func testFocusingEveryDemoRowDoesNothing() {
      let focuser: WindowFocusing = NoFocus()
      for row in DemoWindows.list { focuser.focus(row) }
      XCTAssertEqual(MemoryLayout<NoFocus>.size, 0, "NoFocus holds no state")
    }
  }
#endif
