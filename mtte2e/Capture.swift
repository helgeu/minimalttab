import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Exit code when Screen Recording is not granted (the e2e scripts map it to BLOCKED).
let captureNotGrantedCode: Int32 = 3

/// `capture (--window-id <id> | --pid <pid>) --out <png> [--request]`
/// `capture --check` only reports the permission (exit 3 when it is missing).
/// Saves one window as a PNG at native resolution, cropped to the window.
/// Needs the Screen Recording permission. It asks for it only with `--request`.
func runCapture(_ args: [String]) throws {
  func value(of flag: String) -> String? {
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
  }
  if args.contains("--check") {
    let granted = CGPreflightScreenCaptureAccess()
    emit(["screenRecording": granted])
    if !granted { finish(captureNotGrantedCode) }
    return
  }
  guard let out = value(of: "--out"), value(of: "--window-id") != nil || requestedPid != nil else {
    throw Failure(
      message: "usage: capture (--window-id <id> | --pid <pid>) --out <png> [--request]")
  }
  if !CGPreflightScreenCaptureAccess() {
    if args.contains("--request") { _ = CGRequestScreenCaptureAccess() }
    FileHandle.standardError.write(
      Data(
        ("mtte2e: Screen Recording is not granted: allow mtte2e.app in System Settings, "
          + "Privacy & Security, Screen & System Audio Recording\n").utf8))
    finish(captureNotGrantedCode)
  }
  // Connects to the window server; ScreenCaptureKit asserts without it. `main.swift` calls this
  // function through `run` on the main thread, which `assumeIsolated` checks. Do not mark the function
  // `@MainActor`: the `Task` below would then wait for the main thread that waits for it.
  MainActor.assumeIsolated { _ = NSApplication.shared }
  let windowID = value(of: "--window-id").flatMap { UInt32($0) }
  let pid = requestedPid
  let box = CaptureBox()
  let done = DispatchSemaphore(value: 0)
  Task {
    do {
      box.image = try await captureWindow(id: windowID, pid: pid)
    } catch {
      box.error = "\(error)"
    }
    done.signal()
  }
  if done.wait(timeout: .now() + 20) == .timedOut { throw Failure(message: "capture timed out") }
  if let message = box.error { throw Failure(message: "capture failed: \(message)") }
  guard let image = box.image,
    let destination = CGImageDestinationCreateWithURL(
      URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)
  else { throw Failure(message: "cannot write \(out)") }
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else {
    throw Failure(message: "cannot write \(out)")
  }
  emit(["capture": out, "pixelWidth": image.width, "pixelHeight": image.height])
}

private final class CaptureBox: @unchecked Sendable {
  var image: CGImage?
  var error: String?
}

private func describe(_ window: SCWindow) -> String {
  let pid = window.owningApplication?.processID ?? -1
  return "pid=\(pid) id=\(window.windowID) layer=\(window.windowLayer) "
    + "size=\(Int(window.frame.width))x\(Int(window.frame.height)) "
    + "onScreen=\(window.isOnScreen) active=\(window.isActive)"
}

private func captureWindow(id: UInt32?, pid: Int32?) async throws -> CGImage {
  let content = try await SCShareableContent.excludingDesktopWindows(
    false, onScreenWindowsOnly: false)
  let candidates = content.windows.filter { window in
    if let id { return window.windowID == id }
    return window.owningApplication?.processID == pid
  }
  guard
    let window = candidates.max(by: {
      $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
    })
  else {
    let lines = content.windows.map(describe).joined(separator: "\n  ")
    throw Failure(message: "no window found (\(content.windows.count) listed):\n  \(lines)")
  }
  let filter = SCContentFilter(desktopIndependentWindow: window)
  let config = SCStreamConfiguration()
  let scale = CGFloat(filter.pointPixelScale)
  config.width = Int((window.frame.width * scale).rounded())
  config.height = Int((window.frame.height * scale).rounded())
  config.showsCursor = false
  return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
}
