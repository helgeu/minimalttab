import XCTest

@testable import minimalttab

@MainActor
final class SwitchTraceTests: XCTestCase {
  private let recorder = TelemetrySink.Recorder()
  private var sink: TelemetrySink { .recording(into: recorder) }

  func testShownEndsTheOpenInterval() {
    let trace = SwitchTrace(sink: sink)
    trace.begin()
    trace.finish(.shown)
    XCTAssertEqual(recorder.intervals, ["begin switch", "end switch outcome=shown"])
    XCTAssertNil(trace.current)
  }

  func testCancelledEndsTheOpenInterval() {
    let trace = SwitchTrace(sink: sink)
    trace.begin()
    trace.finish(.cancelled)
    XCTAssertEqual(recorder.intervals, ["begin switch", "end switch outcome=cancelled"])
  }

  func testSecondBeginSupersedesTheFirst() {
    let trace = SwitchTrace(sink: sink)
    trace.begin()
    trace.begin()
    trace.finish(.shown)
    XCTAssertEqual(
      recorder.intervals,
      [
        "begin switch", "end switch outcome=superseded", "begin switch",
        "end switch outcome=shown",
      ])
  }

  func testEveryOutcomeWritesOneSwitchEndWithElapsedMilliseconds() {
    var instant = ContinuousClock.now
    let trace = SwitchTrace(sink: sink, now: { instant })
    trace.begin()
    instant += .milliseconds(41)
    trace.finish(.shown)
    trace.begin()
    instant += .milliseconds(7)
    trace.finish(.cancelled)
    trace.begin()
    instant += .milliseconds(3)
    trace.begin()
    instant += .milliseconds(5)
    trace.finish(.shown)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=switch.end outcome=shown ms=41", "evt=switch.end outcome=cancelled ms=7",
        "evt=switch.end outcome=superseded ms=3", "evt=switch.end outcome=shown ms=5",
      ])
  }

  func testFinishWithNoOpenIntervalRecordsNothing() {
    SwitchTrace(sink: sink).finish(.cancelled)
    XCTAssertEqual(recorder.intervals, [])
    XCTAssertEqual(recorder.messages, [])
  }

  // MARK: hotkey effects

  func testHotkeyEffectsBeginAndCancel() {
    let trace = SwitchTrace(sink: sink)
    var forwarded: [SwitcherEffect] = []
    let observed = HotkeyObserver.observed(
      trace: trace, sink: sink, forward: { forwarded.append($0) })
    let effects: [SwitcherEffect] = [.show(step: 1), .select(step: 2), .commit(step: 2), .hide]
    effects.forEach(observed)
    XCTAssertEqual(forwarded, effects)
    XCTAssertEqual(recorder.intervals, ["begin switch", "end switch outcome=cancelled"])
  }

  func testEveryEffectIsLogged() {
    let observed = HotkeyObserver.observed(
      trace: SwitchTrace(sink: sink), sink: sink, forward: { _ in })
    [SwitcherEffect.show(step: 1), .select(step: 2), .commit(step: 2), .hide].forEach(observed)
    XCTAssertEqual(
      recorder.messages.filter { $0.hasPrefix("evt=hotkey.effect") },
      [
        "evt=hotkey.effect kind=show step=1", "evt=hotkey.effect kind=select step=2",
        "evt=hotkey.effect kind=commit step=2", "evt=hotkey.effect kind=hide",
      ])
  }

  func testShowThenPanelVisibleEndsAsShownAndLaterHideRecordsNothingMore() {
    let trace = SwitchTrace(sink: sink)
    let observed = HotkeyObserver.observed(trace: trace, sink: sink, forward: { _ in })
    observed(.show(step: 1))
    trace.finish(.shown)
    observed(.commit(step: 1))
    observed(.hide)
    XCTAssertEqual(recorder.intervals, ["begin switch", "end switch outcome=shown"])
  }

  func testTapSignalsBecomeEvents() {
    let report = HotkeyObserver.report(by: sink)
    [HotkeySignal.created, .failed, .disabled(.timeout), .disabled(.userInput), .stopped]
      .forEach(report)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=tap.created", "evt=tap.failed", "evt=tap.disabled reason=timeout",
        "evt=tap.disabled reason=user_input", "evt=tap.stopped",
      ])
  }

  // MARK: panel

  private final class FakePanel: SwitcherPresenting {
    var calls: [String] = []
    func show(_ model: PanelModel, on screen: NSScreen?) { calls.append("show") }
    func update(_ model: PanelModel) { calls.append("update") }
    func hide() { calls.append("hide") }
  }

  func testPanelShowRecordsRenderThenEndsSwitchAsShown() {
    let trace = SwitchTrace(sink: sink)
    trace.begin()
    let fake = FakePanel()
    let panel = ObservedPanel(inner: fake, sink: sink, trace: trace)
    panel.show(SwitcherList.model(windows: [], step: 1), on: nil)
    panel.update(SwitcherList.model(windows: [], step: 2))
    panel.hide()
    XCTAssertEqual(fake.calls, ["show", "update", "hide"])
    XCTAssertEqual(
      recorder.intervals,
      ["begin switch", "begin render", "end render", "end switch outcome=shown"])
  }

  func testListIntervalCoversTheRead() {
    let timed = PanelObserver.timed(by: sink) { [recorder] in
      XCTAssertEqual(recorder.intervals, ["begin list"])
      return []
    }
    XCTAssertEqual(timed(), [])
    XCTAssertEqual(recorder.intervals, ["begin list", "end list"])
  }

  // MARK: focus and system

  private final class FakeFocuser: WindowFocusing {
    var focused: [UInt64] = []
    func focus(_ window: WindowInfo) { focused.append(window.id) }
  }

  private func window(minimized: Bool) -> WindowInfo {
    WindowInfo(
      id: 5, windowID: nil, pid: 7, bundleID: nil, appName: "", title: "TITLE-CANARY-7f3a",
      isMinimized: minimized, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
  }

  func testFocuserRecordsPlanSizeThenForwards() {
    let fake = FakeFocuser()
    let focuser = ObservedFocuser(inner: fake, sink: sink)
    focuser.focus(window(minimized: true))
    XCTAssertEqual(recorder.messages, ["evt=focus pid=7 steps=4"])
    XCTAssertEqual(fake.focused, [5])
    XCTAssertFalse(recorder.messages.joined().contains("TITLE-CANARY-7f3a"))
  }

  func testWorkerReportsFocusTargetGone() {
    let app = RunningAppRecord(pid: 7, displayName: "Safari")
    AppWorkerObserver.observed(by: sink, app: app)(.focusTargetGone)
    XCTAssertEqual(recorder.messages, ["evt=focus.target.gone pid=7"])
  }

  func testPermissionChangeIsRecordedAndForwarded() {
    var forwarded: [PermissionState] = []
    let observed = SystemObserver.permissionChanged(by: sink) { forwarded.append($0) }
    observed(.allowed)
    observed(.notAllowed)
    XCTAssertEqual(
      recorder.messages,
      ["evt=permission.changed allowed=true", "evt=permission.changed allowed=false"])
    XCTAssertEqual(forwarded, [.allowed, .notAllowed])
    SystemObserver.settingsOpenFailed(by: sink)()
    XCTAssertEqual(recorder.messages.last, "evt=settings.open.failed")
  }

  private struct FailingLoginItem: LoginItemService {
    var status: LoginItemStatus { .notRegistered }
    func register() throws {
      throw NSError(
        domain: "SMAppServiceErrorDomain", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "SECRET-TEXT"])
    }
    func unregister() throws {}
    func openSettings() {}
  }

  func testLoginItemFailureRecordsCodeNotMessageAndRethrows() {
    let item = ObservedLoginItem(inner: FailingLoginItem(), sink: sink)
    XCTAssertThrowsError(try item.register())
    XCTAssertNoThrow(try item.unregister())
    XCTAssertEqual(recorder.messages, ["evt=login.item.failed code=servicemanagement:1"])
  }

  // MARK: cache decorator, start-up path

  func testCacheObserverRecordsStartupLaunchSeedingChangesAndFocus() {
    let observer = WindowCacheObserver.silent.observed(by: sink)
    let safari = RunningAppRecord(pid: 7, displayName: "Safari")
    observer.launched(safari)
    observer.seeded(6, .missing)
    observer.changed(5)
    observer.focused(7)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=app.launched pid=7 app=Safari", "evt=cache.seeded on_screen=6 numbers=missing",
        "evt=cache.change total=5", "evt=focus.observed pid=7",
      ])
  }

  func testLaunchAndTerminateAreKeptOnDisk() {
    let app = AppName(RunningAppRecord(pid: 1, displayName: "A"))
    XCTAssertEqual(TelemetryEvent.appLaunched(pid: Pid(1), app: app).level, .notice)
    XCTAssertEqual(TelemetryEvent.appTerminated(pid: Pid(1), total: Count(0)).level, .notice)
    XCTAssertEqual(TelemetryEvent.cacheChange(total: Count(0)).level, .debug)
    XCTAssertEqual(TelemetryEvent.tapDisabled(reason: .timeout).level, .error)
  }

  func testAppVersionParsesDigitsAndFallsBack() {
    XCTAssertEqual(AppVersion("1.2.3").token, "1.2.3")
    XCTAssertEqual(AppVersion("2.0-beta").token, "2.0")
    XCTAssertEqual(AppVersion(nil).token, "0")
  }
}
