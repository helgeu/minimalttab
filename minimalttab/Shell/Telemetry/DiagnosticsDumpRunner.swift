#if DEBUG
  import Foundation

  /// Debug only. `--dump-diagnostics` runs inside the app process, because the log store of
  /// this process holds only its own lines. The app starts as usual, waits for start-up, opens
  /// and closes the panel through the real effect path, prints the Copy Diagnostics text on
  /// stdout and exits. `--settle <seconds>` sets the start-up wait (default 2).
  @MainActor
  enum DiagnosticsDumpRunner {
    nonisolated static let flag = "--dump-diagnostics"
    static let defaultSettleSeconds = 2.0
    /// Exit code when the log store cannot be read.
    static let readFailureExitCode: Int32 = 1

    nonisolated static func isRequested(_ arguments: [String]) -> Bool { arguments.contains(flag) }

    /// Starts the run. `show` and `hide` send the effects of the switcher; `facts` builds the header.
    static func start(
      arguments: [String] = CommandLine.arguments, reader: LogStoreReader = .live,
      show: @escaping @MainActor () -> Void, hide: @escaping @MainActor () -> Void,
      facts: @escaping @MainActor () -> DiagnosticsFacts
    ) {
      let settle = settleSeconds(in: arguments) ?? defaultSettleSeconds
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(settle))
        show()
        try? await Task.sleep(for: .milliseconds(500))
        hide()
        let code = await finish(reader: reader, facts: facts())
        if let path = value(of: "--result-file", in: arguments) {
          try? "\(code)\n".write(toFile: path, atomically: true, encoding: .utf8)
        }
        exit(code)
      }
    }

    /// Reads the log until the panel line and the switch line are in it (the store can lag
    /// a moment behind a write), prints the report and returns the exit code.
    private static func finish(reader: LogStoreReader, facts: DiagnosticsFacts) async -> Int32 {
      var lines: [LogLine] = []
      var summary = DiagnosticsSummary()
      for _ in 0..<20 {
        do {
          lines = try await reader.read(since: Date().addingTimeInterval(-15 * 60))
        } catch {
          FileHandle.standardError.write(Data("log store read failed: \(error)\n".utf8))
          return readFailureExitCode
        }
        summary = DiagnosticsSummary.fold(lines.sanitizedRecords)
        if summary.counts[.panelShown] != nil, !summary.switchDurations.isEmpty { break }
        try? await Task.sleep(for: .milliseconds(250))
      }
      let text = DiagnosticsReport.render(facts: facts, summary: summary, lines: lines.reportLines)
      FileHandle.standardOutput.write(Data(text.utf8))
      return 0
    }

    private static func settleSeconds(in arguments: [String]) -> TimeInterval? {
      value(of: "--settle", in: arguments).flatMap(TimeInterval.init)
    }

    private static func value(of name: String, in arguments: [String]) -> String? {
      guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
        return nil
      }
      return arguments[index + 1]
    }
  }
#endif
