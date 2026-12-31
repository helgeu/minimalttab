import XCTest

@testable import minimalttab

final class StatusIconTests: XCTestCase {
  func testLoadedDogImageIsUsed() {
    XCTAssertEqual(StatusIcon.choose(dogLoaded: true), .dog)
  }

  func testMissingDogImageFallsBackToSymbol() {
    XCTAssertEqual(StatusIcon.choose(dogLoaded: false), .fallbackSymbol)
  }
}
