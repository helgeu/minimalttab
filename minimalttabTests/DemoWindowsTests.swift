#if DEBUG
  import XCTest

  @testable import minimalttab

  final class DemoWindowsTests: XCTestCase {
    func testListOrder() {
      XCTAssertEqual(
        DemoWindows.list.map(\.appName),
        ["Safari", "Mail", "Notes", "Terminal", "Calendar", "Finder"])
    }

    func testIdsAreOneToSixAndUnique() {
      XCTAssertEqual(DemoWindows.list.map(\.id), [1, 2, 3, 4, 5, 6])
    }

    func testAllRowsSwitchableWithoutProcess() {
      for row in DemoWindows.list {
        XCTAssertTrue(WindowRules.isSwitchable(row), row.appName)
        XCTAssertEqual(row.pid, 0, row.appName)
        XCTAssertNotNil(row.bundleID, row.appName)
        XCTAssertFalse(row.isMinimized)
        XCTAssertFalse(row.isAppHidden)
      }
    }

    func testTitlesAreGeneric() {
      XCTAssertEqual(
        DemoWindows.list.map(\.title),
        ["Apple Developer", "Inbox", "Shopping list", "~ — zsh", "Calendar", "Downloads"])
    }

    func testIsActiveWithFlag() {
      XCTAssertTrue(DemoWindows.isActive(["minimalttab", "--demo-windows"]))
    }

    func testIsActiveWithoutFlag() {
      XCTAssertFalse(DemoWindows.isActive(["minimalttab"]))
      XCTAssertFalse(DemoWindows.isActive([]))
      XCTAssertFalse(DemoWindows.isActive(["--demo-window", "demo-windows"]))
    }

    func testFlagConstantMatchesParse() {
      XCTAssertEqual(DemoWindows.flag, "--demo-windows")
      XCTAssertTrue(DemoWindows.isActive([DemoWindows.flag]))
    }
  }
#endif
