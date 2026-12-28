import AppKit

let commandName = Notification.Name("io.github.helgeu.mttFixture.command")

@MainActor
final class FixtureDelegate: NSObject, NSApplicationDelegate {
  private var windows: [NSWindow] = []
  private let titles: [String]

  init(titles: [String]) {
    self.titles = titles
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    windows = titles.enumerated().map { index, title in
      let window = NSWindow(
        contentRect: NSRect(x: 100 + index * 40, y: 300 - index * 40, width: 360, height: 200),
        styleMask: [.titled, .closable, .miniaturizable],
        backing: .buffered, defer: false)
      window.title = title
      window.isReleasedWhenClosed = false
      window.makeKeyAndOrderFront(nil)
      return window
    }
    NSApp.activate()
    DistributedNotificationCenter.default().addObserver(
      forName: commandName, object: nil, queue: .main
    ) { note in
      let action = note.userInfo?["action"] as? String ?? ""
      let title = note.userInfo?["title"] as? String
      MainActor.assumeIsolated { self.handle(action: action, title: title) }
    }
  }

  private func handle(action: String, title: String?) {
    let target = windows.first { $0.title == title }
    switch action {
    case "minimize": target?.miniaturize(nil)
    case "unminimize": target?.deminiaturize(nil)
    case "close": target?.close()
    case "hide": NSApp.hide(nil)
    case "unhide": NSApp.unhide(nil)
    case "quit": NSApp.terminate(nil)
    default: break
    }
  }
}

func parseTitles(_ args: [String]) -> [String] {
  guard let index = args.firstIndex(of: "--windows"), index + 1 < args.count else {
    return ["Alpha"]
  }
  return args[index + 1].split(separator: ",").map { String($0) }
}

let requestedTitles = parseTitles(CommandLine.arguments)
if Set(requestedTitles).count != requestedTitles.count {
  FileHandle.standardError.write(Data("mttFixture: window titles must be unique\n".utf8))
  exit(2)
}

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = FixtureDelegate(titles: requestedTitles)
  app.delegate = delegate
  app.setActivationPolicy(.regular)
  app.run()
}
