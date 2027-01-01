import ApplicationServices
import XCTest

@testable import minimalttab

final class PrivateAXTests: XCTestCase {
  private let missing = PrivateAX(symbols: .missing)

  func testMissingSymbolsGiveNoElementAndNoWindowNumber() {
    XCTAssertFalse(missing.canReadWindowNumbers)
    XCTAssertFalse(missing.canBuildElements)
    XCTAssertNil(missing.element(pid: getpid(), id: 42))
    XCTAssertNil(missing.windowNumber(of: AXUIElementCreateSystemWide()))
  }

  func testTheTokenPathNeedsBothSymbols() {
    let onlyWindowNumber = PrivateAXSymbols(
      windowNumber: UnsafeMutableRawPointer(bitPattern: 1), elementFromToken: nil)
    let onlyToken = PrivateAXSymbols(
      windowNumber: nil, elementFromToken: UnsafeMutableRawPointer(bitPattern: 1))
    XCTAssertTrue(PrivateAX(symbols: onlyWindowNumber).canReadWindowNumbers)
    XCTAssertFalse(PrivateAX(symbols: onlyWindowNumber).canBuildElements)
    XCTAssertFalse(PrivateAX(symbols: onlyToken).canReadWindowNumbers)
    XCTAssertFalse(PrivateAX(symbols: onlyToken).canBuildElements)
  }

  func testTokenHasTheMeasuredLayout() {
    let token = PrivateAX.token(pid: 1234, id: 0x0102_0304_0506)
    XCTAssertEqual(token.count, 20)
    token.withUnsafeBytes { bytes in
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 0, as: Int32.self), 1234)
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 4, as: Int32.self), 0)
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self), 0x636f_636f)
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 12, as: UInt64.self), 0x0102_0304_0506)
    }
  }

  /// With the symbol missing, a worker scans nothing and reports `skipped`, so the cache
  /// lists the same windows as without the private call.
  func testWorkerWithMissingSymbolDoesNotScan() {
    let worker = AppWorker(
      pid: getpid(), deliver: { _, _ in }, deliverFocus: { _, _, _ in }, privateAX: missing)
    let answered = expectation(description: "scan answered")
    nonisolated(unsafe) var summary: HiddenScanSummary?
    worker.scanHidden(present: [7, 8], published: [], forgetGhosts: true) {
      summary = $0
      answered.fulfill()
    }
    wait(for: [answered], timeout: 2)
    XCTAssertEqual(summary, .skipped)
  }

  func testWorkerWithNothingWantedDoesNotScan() {
    let worker = AppWorker(
      pid: getpid(), deliver: { _, _ in }, deliverFocus: { _, _, _ in }, privateAX: .live)
    let answered = expectation(description: "scan answered")
    nonisolated(unsafe) var summary: HiddenScanSummary?
    worker.scanHidden(present: [7], published: [7], forgetGhosts: false) {
      summary = $0
      answered.fulfill()
    }
    wait(for: [answered], timeout: 2)
    XCTAssertEqual(summary, .skipped)
  }
}
