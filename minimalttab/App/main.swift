import AppKit
import Foundation

#if DEBUG
  if CommandLine.arguments.contains("--dump-windows") {
    exit(MainActor.assumeIsolated { WindowDumpRunner.run() })
  }
#endif

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
