import AppKit

let commandName = Notification.Name("io.github.helgeu.mttFixture.command")

/// A window that reports the AXDialog subrole while visible, like a real dialog.
final class DialogWindow: NSWindow {
  override func accessibilitySubrole() -> NSAccessibility.Subrole? { .dialog }
}

@MainActor
final class FixtureDelegate: NSObject, NSApplicationDelegate {
  private var windows: [NSWindow] = []
  private let pidFile: String?
  private let textFile: String?
  private let titles: [String]

  init(titles: [String], pidFile: String?, textFile: String?) {
    self.titles = titles
    self.pidFile = pidFile
    self.textFile = textFile
  }

  private func makeTextView() -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    if let textView = scroll.documentView as? NSTextView {
      textView.isRichText = false
      textView.isAutomaticQuoteSubstitutionEnabled = false
      textView.isAutomaticDashSubstitutionEnabled = false
      textView.isAutomaticTextReplacementEnabled = false
      textView.isAutomaticSpellingCorrectionEnabled = false
    }
    return scroll
  }

  private func frontText() -> String {
    (NSApp.keyWindow?.firstResponder as? NSTextView)?.string ?? ""
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    windows = titles.enumerated().map { index, title in
      let window = NSWindow(
        contentRect: NSRect(x: 100 + index * 40, y: 300 - index * 40, width: 360, height: 200),
        styleMask: [.titled, .closable, .miniaturizable],
        backing: .buffered, defer: false)
      window.title = title
      window.isReleasedWhenClosed = false
      let scroll = makeTextView()
      window.contentView = scroll
      window.makeFirstResponder(scroll.documentView)
      window.makeKeyAndOrderFront(nil)
      return window
    }
    NSApp.activate()
    if let pidFile {
      try? "\(getpid())\n".write(toFile: pidFile, atomically: true, encoding: .utf8)
    }
    DistributedNotificationCenter.default().addObserver(
      forName: commandName, object: nil, queue: .main
    ) { note in
      let action = note.userInfo?["action"] as? String ?? ""
      let title = note.userInfo?["title"] as? String
      let target = note.userInfo?["pid"] as? String
      MainActor.assumeIsolated {
        if let target, target != String(getpid()) { return }
        self.handle(action: action, title: title)
      }
    }
  }

  // A dialog: a titled window without minimize and zoom buttons, subrole AXDialog.
  private func openDialog() {
    let dialog = DialogWindow(
      contentRect: NSRect(x: 160, y: 260, width: 280, height: 120),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    dialog.title = "Dialog"
    dialog.isReleasedWhenClosed = false
    dialog.makeKeyAndOrderFront(nil)
    windows.append(dialog)
  }

  private func openSheet() {
    guard let parent = windows.first else { return }
    let sheet = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
      styleMask: [.titled], backing: .buffered, defer: false)
    sheet.isReleasedWhenClosed = false
    parent.beginSheet(sheet)
  }

  private func handle(action: String, title: String?) {
    let target = windows.first { $0.title == title }
    switch action {
    case "minimize": target?.miniaturize(nil)
    case "unminimize": target?.deminiaturize(nil)
    case "close": target?.close()
    case "dialog": openDialog()
    case "sheet": openSheet()
    case "hide": NSApp.hide(nil)
    case "unhide": NSApp.unhide(nil)
    case "report-text":
      if let textFile {
        try? frontText().write(toFile: textFile, atomically: true, encoding: .utf8)
      }
    case "clear-text":
      (NSApp.keyWindow?.firstResponder as? NSTextView)?.string = ""
    case "quit": NSApp.terminate(nil)
    default: break
    }
  }
}

func parseOption(_ name: String, _ args: [String]) -> String? {
  guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
  return args[index + 1]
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
  let pidFile = parseOption("--pid-file", CommandLine.arguments)
  let delegate = FixtureDelegate(
    titles: requestedTitles, pidFile: pidFile,
    textFile: parseOption("--text-file", CommandLine.arguments))
  app.delegate = delegate
  app.setActivationPolicy(.regular)
  app.run()
}
