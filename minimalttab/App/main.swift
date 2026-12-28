import AppKit
import Foundation

#if DEBUG
  if CommandLine.arguments.contains("--dump-windows") {
    do {
      FileHandle.standardOutput.write(try WindowDump.empty.jsonData())
      FileHandle.standardOutput.write(Data("\n".utf8))
      exit(0)
    } catch {
      FileHandle.standardError.write(Data("dump failed: \(error)\n".utf8))
      exit(1)
    }
  }
#endif

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
