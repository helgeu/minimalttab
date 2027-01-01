import XCTest

@testable import minimalttab

final class DiagnosticsValueShapeTests: XCTestCase {
  /// `base` with one more scalar, given by number (the private symbol guard refuses a Unicode
  /// escape in a string literal, in every file).
  private func with(_ scalar: UInt32, after base: String = "App") -> String {
    base + String(Unicode.Scalar(scalar)!)
  }

  func testNameRejectsHiddenAndDirectionalCharacters() {
    let hidden: [(UInt32, String)] = [
      (0x202E, "bidi override U+202E"),
      (0x200D, "zero-width joiner U+200D"),
      (0xE000, "private use U+E000"),
      (0x0378, "unassigned U+0378"),
      (0x0007, "control U+0007"),
    ]
    for (scalar, reason) in hidden {
      XCTAssertFalse(DiagnosticsValueShape.name.accepts(with(scalar)), reason)
    }
  }

  func testNameKeepsPlainAndAccentedNames() {
    for value in ["Safari", "Visual_Studio_Code", "Été", with(0x0301, after: "Cafe"), "日本語"] {
      XCTAssertTrue(DiagnosticsValueShape.name.accepts(value), value)
    }
  }
}
