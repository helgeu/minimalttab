import AppKit

let commandName = Notification.Name("io.github.helgeu.mttFixture.command")

/// While true, a new window is "busy" for its first 1.2 s: every AX role read blocks longer
/// than the AX messaging timeout of MinimAltTab (0.25 s). The reader gets kAXErrorCannotComplete
/// (-25204), while the window list read works (mtt-zp3.77). Set by the `busy` command.
nonisolated(unsafe) var newWindowsBusy = false

/// A window whose role reads are slow for a moment after it opens, like a window of a busy app.
final class FixtureWindow: NSWindow {
  private let busyUntil: Date = newWindowsBusy ? Date().addingTimeInterval(1.2) : .distantPast

  override func accessibilityRole() -> NSAccessibility.Role? {
    if Date() < busyUntil { Thread.sleep(forTimeInterval: 0.4) }
    return super.accessibilityRole()
  }
}

/// A window that reports the AXDialog subrole while visible, like a real dialog.
final class DialogWindow: NSWindow {
  override func accessibilitySubrole() -> NSAccessibility.Subrole? { .dialog }
}

/// A text view that types "<esc>" when it gets the Esc key, so an e2e step can prove that
/// Esc reached the app (mtt-ale.30). The stock text view types nothing for Esc.
final class EscRecordingTextView: NSTextView {
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      insertText("<esc>", replacementRange: selectedRange())
    } else {
      super.keyDown(with: event)
    }
  }
}

@MainActor
final class FixtureDelegate: NSObject, NSApplicationDelegate {
  private var windows: [NSWindow] = []
  private var floating: NSPanel?
  private let pidFile: String?
  private let textFile: String?
  private let titles: [String]

  init(titles: [String], pidFile: String?, textFile: String?) {
    self.titles = titles
    self.pidFile = pidFile
    self.textFile = textFile
  }

  private func makeTextView() -> NSScrollView {
    let scroll = NSScrollView(frame: .zero)
    scroll.hasVerticalScroller = true
    let textView = EscRecordingTextView(frame: .zero)
    textView.autoresizingMask = [.width]
    textView.isVerticallyResizable = true
    textView.isRichText = false
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    scroll.documentView = textView
    return scroll
  }

  private func frontText() -> String {
    (NSApp.keyWindow?.firstResponder as? NSTextView)?.string ?? ""
  }

  private func makeWindow(title: String, index: Int, key: Bool) -> NSWindow {
    let window = FixtureWindow(
      contentRect: NSRect(x: 100 + index * 40, y: 300 - index * 40, width: 360, height: 200),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    window.title = title
    // Apple: NSWindow.CollectionBehavior.fullScreenPrimary lets toggleFullScreen(_:) work.
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.isReleasedWhenClosed = false
    let scroll = makeTextView()
    window.contentView = scroll
    window.makeFirstResponder(scroll.documentView)
    if key { window.makeKeyAndOrderFront(nil) } else { window.orderBack(nil) }
    return window
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    windows = titles.enumerated().map { index, title in
      makeWindow(title: title, index: index, key: true)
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

  /// A Dock click, or `NSWorkspace.openApplication` on the running app, sends the reopen event.
  /// With no visible window, the fixture opens one titled "Reopened".
  func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag { windows.append(makeWindow(title: "Reopened", index: windows.count, key: true)) }
    return true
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

  /// A window above layer 0, like the floating window of Outlook. It never takes focus.
  private func openFloating() {
    guard floating == nil else { return }
    let panel = NSPanel(
      contentRect: NSRect(x: 300, y: 300, width: 300, height: 200),
      styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.title = "Floating"
    panel.level = .floating
    panel.isReleasedWhenClosed = false
    panel.orderFrontRegardless()
    floating = panel
  }

  private func handle(action: String, title: String?) {
    let target = windows.first { $0.title == title }
    if handleWindow(action, target) { return }
    if handleOpening(action, title: title, target: target) { return }
    handleApp(action, title: title)
  }

  /// Actions on one window. Returns false for an action of another kind.
  private func handleWindow(_ action: String, _ target: NSWindow?) -> Bool {
    switch action {
    case "minimize": target?.miniaturize(nil)
    case "unminimize": target?.deminiaturize(nil)
    case "close": target?.close()
    case "orderout": target?.orderOut(nil)
    case "orderin": target?.makeKeyAndOrderFront(nil)
    case "fullscreen": target?.toggleFullScreen(nil)
    default: return false
    }
    return true
  }

  /// Actions that open or close extra windows. Returns false for an action of another kind.
  private func handleOpening(_ action: String, title: String?, target: NSWindow?) -> Bool {
    switch action {
    case "dialog": openDialog()
    case "open":
      if let title, target == nil {
        windows.append(makeWindow(title: title, index: windows.count, key: false))
      }
    case "float": openFloating()
    case "unfloat":
      floating?.close()
      floating = nil
    default: return false
    }
    return true
  }

  private func handleApp(_ action: String, title: String?) {
    switch action {
    case "busy": newWindowsBusy = title == "on"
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
