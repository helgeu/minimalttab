import Sparkle
import XCTest

@testable import minimalttab

final class UpdateFailureTests: XCTestCase {
  private let sparkle = UpdateFailure.sparkleDomain

  func testConstantsMatchSparkle() {
    XCTAssertEqual(sparkle, SUSparkleErrorDomain)
    XCTAssertEqual(UpdateFailure.noUpdateCode, Int(SUError.noUpdateError.rawValue))
    XCTAssertEqual(
      UpdateFailure.installationCanceledCode, Int(SUError.installationCanceledError.rawValue))
    XCTAssertEqual(
      UpdateFailure.installationAuthorizeLaterCode,
      Int(SUError.installationAuthorizeLaterError.rawValue))
  }

  func testNoUpdateIsNotReported() {
    XCTAssertFalse(UpdateFailure.isReportable(domain: sparkle, code: 1001))
  }

  func testUserCancelCodesAreNotReported() {
    XCTAssertFalse(UpdateFailure.isReportable(domain: sparkle, code: 4007))
    XCTAssertFalse(UpdateFailure.isReportable(domain: sparkle, code: 4008))
  }

  func testRealSparkleErrorsAreReported() {
    XCTAssertTrue(UpdateFailure.isReportable(domain: sparkle, code: 1000))  // appcast parse
    XCTAssertTrue(UpdateFailure.isReportable(domain: sparkle, code: 2001))  // download
    XCTAssertTrue(UpdateFailure.isReportable(domain: sparkle, code: 3001))  // signature
  }

  func testSameCodeInAnotherDomainIsReported() {
    XCTAssertTrue(UpdateFailure.isReportable(domain: NSURLErrorDomain, code: 1001))
    XCTAssertTrue(UpdateFailure.isReportable(domain: NSCocoaErrorDomain, code: 4007))
  }
}
