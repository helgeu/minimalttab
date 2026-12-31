#if DEBUG
  import AppKit
  import Foundation

  /// Debug only. Starts the window cache, waits for the first refresh, prints the
  /// cache as JSON, and returns the exit code. No UI starts.
  @MainActor
  enum WindowDumpRunner {
    /// Exit code when an app window read failed or never finished. The dump is not printed.
    static let axFailureExitCode: Int32 = 3
    /// Exit code when a `--require-pid` value is missing or not a number.
    static let usageExitCode: Int32 = 2

    static func run(arguments: [String] = CommandLine.arguments) -> Int32 {
      // `--require-pid <pid>` (repeatable): only a failed read of these pids fails the dump.
      // A failure in another app prints as a note. Without it every app is required.
      let required: Set<Int32>?
      switch RequirePidArguments.parse(arguments) {
      case .allApps: required = nil
      case .pids(let pids): required = pids
      case .invalid(let message):
        FileHandle.standardError.write(Data(message.utf8))
        return usageExitCode
      }
      let settleSeconds = settle(in: arguments) ?? 2.0
      guard AXIsProcessTrusted() else {
        FileHandle.standardError.write(
          Data(Permission.noPermissionMessage(pane: .current).utf8))
        return 1
      }
      let ledger = LedgerBox()
      let store = WindowCacheStore(observer: ledger.observer())
      store.start()
      let deadline = Date().addingTimeInterval(settleSeconds)
      while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      }
      let decision = ledger.decision(required: required)
      if !decision.report.isEmpty {
        FileHandle.standardError.write(Data(decision.report.utf8))
        if !decision.blocking.isEmpty && !arguments.contains("--allow-ax-failures") {
          return axFailureExitCode
        }
      }
      do {
        FileHandle.standardOutput.write(try WindowDump.make(from: store.cache).jsonData())
        FileHandle.standardOutput.write(Data("\n".utf8))
        return 0
      } catch {
        FileHandle.standardError.write(Data("dump failed: \(error)\n".utf8))
        return 1
      }
    }

    /// `--allow-ax-failures` prints the dump and exits 0 after the same stderr report.
    /// `--settle <seconds>` keeps the cache running longer. The MRU order needs
    /// focus changes that happen after the start.
    private static func settle(in arguments: [String]) -> TimeInterval? {
      guard let index = arguments.firstIndex(of: "--settle"), index + 1 < arguments.count
      else { return nil }
      return TimeInterval(arguments[index + 1])
    }
  }

  /// Collects the worker signals. Workers report from their own queues.
  private final class LedgerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var ledger = AXReadLedger()

    func decision(required: Set<Int32>?) -> AXReadLedger.Decision {
      lock.lock()
      defer { lock.unlock() }
      return ledger.decide(required: required)
    }

    private func update(_ change: (inout AXReadLedger) -> Void) {
      lock.lock()
      defer { lock.unlock() }
      change(&ledger)
    }

    @MainActor
    func observer() -> WindowCacheObserver {
      var observer = WindowCacheObserver.silent
      observer.launched = { app in self.update { $0.launched(pid: app.pid, name: app.displayName) }
      }
      observer.terminated = { pid, _ in self.update { $0.terminated(pid: pid) } }
      observer.workerReport = { app in
        { signal in
          switch signal {
          case .readSucceeded:
            self.update { $0.readSucceeded(pid: app.pid) }
          case .readFailed(let code, let attempt):
            self.update { $0.readFailed(pid: app.pid, code: code, attempt: attempt) }
          default: break
          }
        }
      }
      return observer
    }
  }
#endif
