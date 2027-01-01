import XCTest

@testable import minimalttab

final class MenuRebuildGateTests: XCTestCase {
  func testRebuildRunsAtOnceWhileTheMenuIsClosed() {
    var gate = MenuRebuildGate()
    XCTAssertTrue(gate.request())
    XCTAssertFalse(gate.isPending)
  }

  func testRebuildWaitsWhileTheMenuIsOpen() {
    var gate = MenuRebuildGate()
    gate.didOpen()
    XCTAssertFalse(gate.request())
    XCTAssertTrue(gate.isPending)
  }

  func testPendingRebuildRunsOnceWhenTheMenuCloses() {
    var gate = MenuRebuildGate()
    gate.didOpen()
    _ = gate.request()
    _ = gate.request()
    XCTAssertTrue(gate.didClose())
    XCTAssertFalse(gate.isPending)
    XCTAssertFalse(gate.didClose())
  }

  func testClosingWithNoRequestRebuildsNothing() {
    var gate = MenuRebuildGate()
    gate.didOpen()
    XCTAssertFalse(gate.didClose())
  }

  func testRebuildRunsAtOnceAfterTheMenuClosed() {
    var gate = MenuRebuildGate()
    gate.didOpen()
    _ = gate.didClose()
    XCTAssertTrue(gate.request())
  }
}
