import XCTest

@testable import minimalttab

final class UpdateDotPlacementTests: XCTestCase {
  func testFrameOn22PointBar() {
    let frame = UpdateDotPlacement.frame(inButtonOfSize: CGSize(width: 22, height: 22))
    XCTAssertEqual(frame, CGRect(x: 14.5, y: 12.5, width: 5, height: 5))
    XCTAssertEqual(frame.midX, 17)
    XCTAssertEqual(frame.midY, 15)
  }

  func testFrameOn24PointBarStaysInsideTheButton() {
    let button = CGSize(width: 24, height: 24)
    let frame = UpdateDotPlacement.frame(inButtonOfSize: button)
    XCTAssertEqual(frame.midX, 18)
    XCTAssertEqual(frame.midY, 16)
    XCTAssertTrue(CGRect(origin: .zero, size: button).contains(frame))
  }
}
