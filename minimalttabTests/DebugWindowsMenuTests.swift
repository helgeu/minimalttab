#if DEBUG
  import AppKit
  import XCTest

  @testable import minimalttab

  @MainActor
  final class DebugWindowsMenuTests: XCTestCase {
    func testAttachTwiceToSameMenuAddsOneItem() {
      let debug = DebugWindowsMenu { [] }
      let menu = NSMenu()
      debug.attach(to: menu)
      debug.attach(to: menu)
      XCTAssertEqual(menu.items.count, 1)
    }

    func testAttachToNewMenuMovesItem() {
      let debug = DebugWindowsMenu { [] }
      let old = NSMenu()
      let new = NSMenu()
      debug.attach(to: old)
      debug.attach(to: new)
      XCTAssertEqual(old.items.count, 0)
      XCTAssertEqual(new.items.count, 1)
    }
  }
#endif
