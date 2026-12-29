#if DEBUG
  import AppKit
  import Foundation

  /// Debug only. Starts the window cache, waits for the first refresh, prints the
  /// cache as JSON, and returns the exit code. No UI starts.
  @MainActor
  enum WindowDumpRunner {
    static func run(arguments: [String] = CommandLine.arguments) -> Int32 {
      let settleSeconds = settle(in: arguments) ?? 2.0
      guard AXIsProcessTrusted() else {
        FileHandle.standardError.write(
          Data("dump failed: no System & App Protection Override permission for MinimAltTab\n".utf8)
        )
        return 1
      }
      let store = WindowCacheStore()
      store.start()
      let deadline = Date().addingTimeInterval(settleSeconds)
      while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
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

    /// `--settle <seconds>` keeps the cache running longer. The MRU order needs
    /// focus changes that happen after the start.
    private static func settle(in arguments: [String]) -> TimeInterval? {
      guard let index = arguments.firstIndex(of: "--settle"), index + 1 < arguments.count
      else { return nil }
      return TimeInterval(arguments[index + 1])
    }
  }
#endif
