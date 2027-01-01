import AppKit

/// How one Copy Diagnostics run ended.
enum CopyDiagnosticsOutcome: Equatable, Sendable {
  case copied
  /// A copy was already running. Nothing changed.
  case busy
  /// The log store could not be read. The pasteboard is unchanged.
  case failed
}

/// Copy Diagnostics: reads the log of this process off the main actor, builds the report and
/// puts it on the pasteboard. The log reader, the header facts and the pasteboard are ports,
/// so a test runs it without the real log store or the real pasteboard.
@MainActor
final class DiagnosticsCopier {
  static let window: TimeInterval = 15 * 60

  private let reader: LogStoreReader
  private let facts: @MainActor () -> DiagnosticsFacts
  private let pasteboard: @MainActor (String) -> Void
  private let now: @MainActor () -> Date

  private(set) var state: CopyDiagnosticsState = .idle {
    didSet { if state != oldValue { onStateChange?(state) } }
  }
  var onStateChange: ((CopyDiagnosticsState) -> Void)?

  init(
    reader: LogStoreReader, facts: @escaping @MainActor () -> DiagnosticsFacts,
    pasteboard: @escaping @MainActor (String) -> Void,
    now: @escaping @MainActor () -> Date = { Date() }
  ) {
    self.reader = reader
    self.facts = facts
    self.pasteboard = pasteboard
    self.now = now
  }

  func copy() async -> CopyDiagnosticsOutcome {
    guard state == .idle else { return .busy }
    state = .copying
    defer { state = .idle }
    do {
      let lines = try await reader.read(since: now().addingTimeInterval(-Self.window))
      pasteboard(
        DiagnosticsReport.render(
          facts: facts(), summary: DiagnosticsSummary.fold(lines.sanitizedRecords),
          lines: lines.reportLines))
      return .copied
    } catch {
      return .failed
    }
  }
}

/// The general pasteboard. It holds the text as plain string only.
@MainActor
func writeToGeneralPasteboard(_ text: String) {
  let board = NSPasteboard.general
  board.clearContents()
  board.setString(text, forType: .string)
}
