import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private var monitor: PermissionMonitor?
  private let sink = TelemetrySink.osLog
  private lazy var windowCache = WindowCacheStore(
    observer: WindowCacheObserver.silent.observed(by: sink))
  #if DEBUG
    private lazy var debugWindows = DebugWindowsMenu { [windowCache] in windowCache.cache.windows }
  #endif
  private lazy var trace = SwitchTrace(sink: sink)
  private lazy var hotkey = HotkeyTap(report: HotkeyObserver.report(by: sink))
  private lazy var loginItem: LoginItemService = ObservedLoginItem(
    inner: MainAppLoginItem(), sink: sink)
  private var updater: Updater?
  private let updateDot = makeUpdateDot()
  private var permission: PermissionState = .notAllowed
  private var switcherFocuser: WindowFocusing {
    #if DEBUG
      if DemoWindows.isActive(CommandLine.arguments) { return NoFocus() }
    #endif
    return ObservedFocuser(
      inner: WindowFocuser { [windowCache] in windowCache.worker(for: $0) }, sink: sink)
  }
  private var switcherWindows: () -> [WindowInfo] {
    #if DEBUG
      if DemoWindows.isActive(CommandLine.arguments) { return { DemoWindows.list } }
    #endif
    return PanelObserver.timed(by: sink) { [windowCache, appsSetting] in
      windowCache.cache.panelList(includeAppsWithoutWindows: appsSetting.isOn)
    }
  }
  private lazy var switcher = SwitcherController(
    panel: ObservedPanel(inner: SwitcherPanel(), sink: sink, trace: trace),
    focuser: switcherFocuser,
    windows: switcherWindows,
    screen: { [weak self] in self?.panelScreen() },
    didShow: PanelObserver.observed(
      by: sink, cache: { [windowCache] in windowCache.cache },
      runningRegular: {
        NSWorkspace.shared.runningApplications
          .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
          .map(\.processIdentifier)
      },
      windowServerCounts: WindowStackOrder.layerZeroCountsByPid))
  private let displaySetting = PanelDisplaySetting(defaults: .standard)
  private let appsSetting = AppsWithoutWindowsSetting(defaults: .standard)
  private let launched = Date()
  private var rebuildGate = MenuRebuildGate()
  private lazy var diagnosticsCopier = DiagnosticsCopier(
    reader: .live,
    facts: { [self] in
      .live(
        launched: launched, accessibilityAllowed: permission == .allowed,
        eventTapActive: hotkey.isActive)
    },
    pasteboard: writeToGeneralPasteboard)

  func applicationDidFinishLaunching(_ notification: Notification) {
    let osVersion = ProcessInfo.processInfo.operatingSystemVersion
    let info = Bundle.main.infoDictionary
    sink.event(
      .appStarted(
        version: AppVersion(info?[AppInfo.versionKey] as? String),
        build: AppVersion(info?[AppInfo.buildKey] as? String),
        macos: AppVersion(parts: [
          osVersion.majorVersion, osVersion.minorVersion, osVersion.patchVersion,
        ])))
    hotkey.onEffect = HotkeyObserver.observed(
      trace: trace, sink: sink, forward: { [switcher] in switcher.run($0) })
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = statusImage()
    statusItem = item
    item.button?.addSubview(updateDot)
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.rebuildMenu(self?.permission ?? .notAllowed) }
    }
    let updater = Updater(sink: sink)
    updater.onChange = { [weak self] in
      guard let self else { return }
      self.rebuildMenu(self.permission)
    }
    self.updater = updater
    diagnosticsCopier.onStateChange = { [weak self] state in
      if let menu = self?.statusItem?.menu { applyCopyDiagnostics(state, to: menu) }
    }
    observeInterruptions()
    let monitor = PermissionMonitor(
      onChange: SystemObserver.permissionChanged(by: sink) { [weak self] state in
        self?.permissionChanged(state)
      },
      onOpenFailed: SystemObserver.settingsOpenFailed(by: sink))
    self.monitor = monitor
    rebuildMenu(monitor.state)
    updateServices(monitor.state)
    monitor.start()
    #if DEBUG
      startDiagnosticsDumpIfRequested()
    #endif
  }

  #if DEBUG
    private func startDiagnosticsDumpIfRequested() {
      guard DiagnosticsDumpRunner.isRequested(CommandLine.arguments) else { return }
      DiagnosticsDumpRunner.start(
        show: { [hotkey] in hotkey.onEffect(.show(step: 1)) },
        hide: { [hotkey] in hotkey.onEffect(.hide) },
        facts: { [self] in
          .live(
            launched: launched, accessibilityAllowed: permission == .allowed,
            eventTapActive: hotkey.isActive)
        })
    }
  #endif

  /// The dog face template image. The system symbol takes over when the asset fails to load.
  private func statusImage() -> NSImage? {
    let dog = NSImage(named: "StatusIcon")
    switch StatusIcon.choose(dogLoaded: dog != nil) {
    case .dog:
      dog?.isTemplate = true
      dog?.accessibilityDescription = "MinimAltTab"
      return dog
    case .fallbackSymbol:
      sink.event(.statusIconFallback)
      return NSImage(
        systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "MinimAltTab")
    }
  }

  @objc func showAbout() {
    AboutPanel.show()
  }

  @objc func checkForUpdates() {
    updater?.checkForUpdates()
  }

  @objc func toggleAutomaticChecks() {
    updater?.toggleAutomaticChecks()
  }

  @objc func copyDiagnostics() {
    Task { @MainActor in
      guard await diagnosticsCopier.copy() == .failed else { return }
      let alert = NSAlert()
      alert.messageText = "Copy Diagnostics"
      alert.informativeText = "MinimAltTab could not read its log. Nothing was copied."
      alert.runModal()
    }
  }

  private func observeInterruptions() {
    let center = NSWorkspace.shared.notificationCenter
    let names: [(Notification.Name, SystemInterruption)] = [
      (NSWorkspace.sessionDidResignActiveNotification, .sessionResigned),
      (NSWorkspace.screensDidSleepNotification, .screensSleep),
      (NSWorkspace.willSleepNotification, .systemSleep),
      (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive),
      (NSWorkspace.screensDidWakeNotification, .screensWake),
    ]
    for (name, reason) in names {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.hotkey.interrupt(reason) }
      }
    }
  }

  @objc func openPermissionSettings() {
    monitor?.openSettings()
  }

  @objc func toggleLaunchAtLogin() {
    if let message = performLoginItemToggle(loginItem) {
      let alert = NSAlert()
      alert.messageText = "Launch at login"
      alert.informativeText = message
      alert.runModal()
    }
    rebuildMenu(permission)
  }

  private func panelScreen() -> NSScreen? {
    let displays = DisplayProvider.connected
    let target = PanelDisplay.target(
      choice: displaySetting.choice(for: DisplaySetup.key(displays.map(\.id))),
      connected: displays.map(\.id),
      main: DisplayProvider.mainID,
      focused: DisplayProvider.displayID(at: windowCache.focusedWindowCenter),
      mouse: DisplayProvider.mouseID)
    return target.flatMap(DisplayProvider.screen(for:))
  }

  func menuDidClose(_ menu: NSMenu) {
    if rebuildGate.didClose() { installMenu() }
  }

  func menuWillOpen(_ menu: NSMenu) {
    rebuildGate.didOpen()
    monitor?.refresh()
    applyLoginStatus(loginItem.status, to: menu)
    #if DEBUG
      debugWindows.reload()
    #endif
  }

  private func permissionChanged(_ state: PermissionState) {
    permission = state
    if let menu = statusItem?.menu { applyPermission(state, to: menu) }
    updateServices(state)
  }

  private func updateServices(_ state: PermissionState) {
    if Permission.runsServices(for: state) {
      hotkey.start()
      windowCache.start()
    } else {
      hotkey.stop()
      windowCache.stop()
    }
  }
}

// MARK: status menu

extension AppDelegate {
  @objc func chooseDisplay(_ sender: NSMenuItem) {
    let choice = DisplayChoice(stored: sender.representedObject as? String)
    let key = currentSetupKey
    let name = DisplayProvider.connected.first { .display($0.id) == choice }?.name
    displaySetting.set(choice, name: name ?? displaySetting.lastName(for: key), for: key)
    rebuildMenu(permission)
  }

  @objc func forgetOtherSetups() {
    displaySetting.forgetOthers(keeping: currentSetupKey)
    rebuildMenu(permission)
  }

  @objc func toggleAppsWithoutWindows() {
    appsSetting.isOn.toggle()
    rebuildMenu(permission)
  }

  private var currentSetupKey: String {
    DisplaySetup.key(DisplayProvider.connected.map(\.id))
  }

  private var updateMenuState: UpdateMenuState {
    updater?.menuState
      ?? UpdateMenuState.make(
        UpdateMenuInput(
          policy: .disabled(.noFeed), canCheck: false, automaticChecks: false, availableVersion: nil
        ))
  }

  /// Rebuilds the menu. While the menu is open it stays the same object: the rebuild runs when
  /// the menu closes, and the permission items change in place at once.
  private func rebuildMenu(_ state: PermissionState) {
    permission = state
    let updates = updateMenuState
    if let button = statusItem?.button {
      updateDot.frame = UpdateDotPlacement.frame(inButtonOfSize: button.bounds.size)
    }
    updateDot.isHidden = !updates.showDot
    if rebuildGate.request() {
      installMenu()
    } else if let menu = statusItem?.menu {
      applyPermission(state, to: menu)
    }
  }

  private func installMenu() {
    let state = permission
    let key = currentSetupKey
    let updates = updateMenuState
    let content = StatusMenuContent(
      version: AppInfo.versionString(from: Bundle.main.infoDictionary),
      permission: state, loginStatus: loginItem.status,
      displayEntries: PanelDisplay.menuEntries(
        choice: displaySetting.choice(for: key), lastName: displaySetting.lastName(for: key),
        displays: DisplayProvider.connected),
      canForgetSetups: displaySetting.memory.hasOtherSetups(than: key),
      showAppsWithoutWindows: appsSetting.isOn,
      updateItems: updates.items,
      copyDiagnosticsState: diagnosticsCopier.state)
    let actions = StatusMenuActions(
      target: self,
      showAbout: #selector(showAbout),
      checkForUpdates: #selector(checkForUpdates),
      toggleAutomaticChecks: #selector(toggleAutomaticChecks),
      copyDiagnostics: #selector(copyDiagnostics),
      openSettings: #selector(openPermissionSettings),
      toggleLogin: #selector(toggleLaunchAtLogin),
      chooseDisplay: #selector(chooseDisplay(_:)),
      forgetSetups: #selector(forgetOtherSetups),
      toggleAppsWithoutWindows: #selector(toggleAppsWithoutWindows))
    statusItem?.menu = makeStatusMenu(content, actions: actions)
    statusItem?.menu?.delegate = self
    #if DEBUG
      if let menu = statusItem?.menu { debugWindows.attach(to: menu) }
    #endif
  }
}

@MainActor
private func makeUpdateDot() -> NSView {
  let size = UpdateDotPlacement.size
  let dot = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
  dot.wantsLayer = true
  dot.layer?.cornerRadius = size / 2
  dot.layer?.backgroundColor = NSColor.systemOrange.cgColor
  dot.isHidden = true
  dot.setAccessibilityElement(false)
  return dot
}
