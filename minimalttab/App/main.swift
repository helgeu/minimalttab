import AppKit
import Foundation

#if DEBUG
  if CommandLine.arguments.contains("--dump-windows") {
    if let index = CommandLine.arguments.firstIndex(of: "--app-pid-file"),
      index + 1 < CommandLine.arguments.count
    {
      try? "\(getpid())\n".write(
        toFile: CommandLine.arguments[index + 1], atomically: true, encoding: .utf8)
    }
    let code = MainActor.assumeIsolated { WindowDumpRunner.run() }
    if let index = CommandLine.arguments.firstIndex(of: "--result-file"),
      index + 1 < CommandLine.arguments.count
    {
      try? "\(code)\n".write(
        toFile: CommandLine.arguments[index + 1], atomically: true, encoding: .utf8)
    }
    exit(code)
  }
#endif

#if DEBUG
  if DiagnosticsDumpRunner.isRequested(CommandLine.arguments),
    let index = CommandLine.arguments.firstIndex(of: "--app-pid-file"),
    index + 1 < CommandLine.arguments.count
  {
    try? "\(getpid())\n".write(
      toFile: CommandLine.arguments[index + 1], atomically: true, encoding: .utf8)
  }
#endif

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
