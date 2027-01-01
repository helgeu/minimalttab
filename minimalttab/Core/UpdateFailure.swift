import Foundation

/// Decides which errors of `SPUUpdaterDelegate.updater(_:didAbortWithError:)` are failures.
/// Sparkle ends every check that does not install an update with this call, so most
/// aborts are not failures. The codes are the values of `SUError` (`SUErrors.h`, Sparkle 2.11.2);
/// `UpdateFailureTests` compares them with the Sparkle constants.
enum UpdateFailure {
  static let sparkleDomain = "SUSparkleErrorDomain"
  /// `SUError.noUpdateError`: the check found nothing newer.
  static let noUpdateCode = 1001
  /// `SUError.installationCanceledError`: the user cancelled the install.
  static let installationCanceledCode = 4007
  /// `SUError.installationAuthorizeLaterError`: the user chose to authorize the install later.
  static let installationAuthorizeLaterCode = 4008

  /// True when the abort is a real failure and the app reports `update.failed`.
  /// A check with no update and a choice of the user are not failures.
  static func isReportable(domain: String, code: Int) -> Bool {
    guard domain == sparkleDomain else { return true }
    switch code {
    case noUpdateCode, installationCanceledCode, installationAuthorizeLaterCode: return false
    default: return true
    }
  }
}
