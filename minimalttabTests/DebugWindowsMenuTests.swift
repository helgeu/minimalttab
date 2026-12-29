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

    func testAttachKeepsMenuDelegate() {
      let owner = MenuDelegateStub()
      let menu = NSMenu()
      menu.delegate = owner
      DebugWindowsMenu { [] }.attach(to: menu)
      XCTAssertTrue(menu.delegate === owner)
    }

    func testReloadUpdatesWindowCount() {
      let count = Counter()
      let debug = DebugWindowsMenu {
        (0..<count.value).map {
          WindowInfo(
            id: UInt64($0), windowID: nil, pid: 1, bundleID: nil, appName: "A", title: "t",
            isMinimized: false, isAppHidden: false, role: nil, subrole: nil)
        }
      }
      let menu = NSMenu()
      debug.attach(to: menu)
      XCTAssertEqual(menu.items.first?.title, "Debug: Windows (0)")
      count.value = 2
      debug.reload()
      XCTAssertEqual(menu.items.first?.title, "Debug: Windows (2)")
    }
  }

  private final class Counter { var value = 0 }

  private final class MenuDelegateStub: NSObject, NSMenuDelegate {}
#endif
