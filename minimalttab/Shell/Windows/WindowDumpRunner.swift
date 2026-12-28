#if DEBUG
  import AppKit
  import Foundation

  /// Debug only. Starts the window cache, waits for the first refresh, prints the
  /// cache as JSON, and returns the exit code. No UI starts.
  @MainActor
  enum WindowDumpRunner {
    static func run(settleSeconds: TimeInterval = 2.0) -> Int32 {
      guard AXIsProcessTrusted() else {
        FileHandle.standardError.write(
          Data("dump failed: no Device Control and Data Access permission for this process\n".utf8))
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
  }
#endif
