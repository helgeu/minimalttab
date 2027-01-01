// PRIVATE API: two undocumented Accessibility functions, looked up with dlsym at run time.
//
// This is the ONLY file that names a private symbol or calls dlsym. The owner allowed it on
// 2027-01-01 (AGENTS.md "Clean-room", second exception; docs/PLAN.md rows "Private API" and
// "Hidden windows: private AX element"). `scripts/check-private-symbols.sh` fails when a
// private name appears in any other file. The ban on private Space calls (CGS, SLS) stays.
//
// UNDOCUMENTED: Apple documents neither function. Both can change or vanish in any macOS.
//
// WHY: while a full-screen Space is active, apps leave the windows of other desktops out of
// kAXWindowsAttribute. A window that no list ever gave has no element, so the switcher could
// not list it or raise it. The system window list (CGWindowListCopyWindowInfo, public) still
// holds its window number. The first function below builds an AX element for it.
//
// FUNCTIONS:
//   1. _AXUIElementGetWindow: AXError f(AXUIElementRef, CGWindowID *): the window number of
//      an element. The app used it before this file existed.
//   2. _AXUIElementCreateWithRemoteToken: AXUIElementRef f(CFDataRef): an element from a
//      token of 20 bytes, native byte order: Int32 pid, Int32 0, UInt32 0x636f636f,
//      UInt64 element id. The element id is a counter of the app (ids rise with the
//      creation of elements). It is NOT a window number. Most ids are child elements
//      (buttons, groups). So the caller scans ids and keeps an element only when its role
//      is AXWindow, its subrole is standard and its window number (function 1) is a number
//      of the system window list. The caller owns the result (the name has "Create").
//
// TESTED ON: macOS 27.3.1 (26C91), arm64, 2027-01-01 (spike mtt-bom.14).
//
// SYMBOL MISSING: the lookup gives nil and the functions below return nil or false. The
// app then behaves as without this file: it lists the windows that the public AX list
// gives, and nothing else changes. Nothing crashes.
//
// MEASURED (mtt-bom.14, Phase 1 and 2): both symbols exist through the default lookup handle (no library is opened).
// The token layout works. For 17 of 17 windows that the public list also had, the built
// element was CFEqual to the listed one. Of 33 windows that the public list omitted, 20
// gave a standard window with title, position and size, 6 gave AXDialog, and 7 gave no
// element (ghost rows of the system list: 500x500 at (0,1192)). Built elements stayed valid
// across Space changes (55 of 55). AXRaise plus activate switched to the Space of the window
// (see Core/HiddenFocusPlan.swift for the two-stage focus). A scan of 1000 ids costs about
// 35 ms. Not measured: minimized windows, windows of hidden apps, ids above 5000.
//
// FROM PUBLIC KNOWLEDGE: the function names, the argument types and the token layout, as
// other developers reported them in public issues and documentation of window switchers.
// They are not from Apple. The measurements above confirmed them on this Mac. No code and
// no comments were copied from any other project.
import ApplicationServices
import Darwin
import Foundation

/// The two function addresses. `live` looks them up. `missing` models a macOS without them.
struct PrivateAXSymbols: @unchecked Sendable {
  let windowNumber: UnsafeMutableRawPointer?
  let elementFromToken: UnsafeMutableRawPointer?

  private static var defaultHandle: UnsafeMutableRawPointer? {
    UnsafeMutableRawPointer(bitPattern: -2)
  }

  static let live = PrivateAXSymbols(
    windowNumber: dlsym(defaultHandle, "_AXUIElementGetWindow"),
    elementFromToken: dlsym(defaultHandle, "_AXUIElementCreateWithRemoteToken"))

  static let missing = PrivateAXSymbols(windowNumber: nil, elementFromToken: nil)
}

/// The typed API of this file. The rest of the app uses only this.
struct PrivateAX: @unchecked Sendable {
  private typealias GetWindow =
    @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError
  private typealias ElementFromToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

  /// `live` looks the symbols up once.
  static let live = PrivateAX(symbols: .live)

  private let getWindow: GetWindow?
  private let elementFromToken: ElementFromToken?

  init(symbols: PrivateAXSymbols) {
    getWindow = symbols.windowNumber.map { unsafeBitCast($0, to: GetWindow.self) }
    elementFromToken = symbols.elementFromToken.map {
      unsafeBitCast($0, to: ElementFromToken.self)
    }
  }

  /// True when `windowNumber(of:)` can work on this macOS.
  var canReadWindowNumbers: Bool { getWindow != nil }

  /// True when `element(pid:id:)` can work on this macOS.
  var canBuildElements: Bool { elementFromToken != nil && getWindow != nil }

  /// The window number (`kCGWindowNumber`) of an AX window, or nil.
  func windowNumber(of element: AXUIElement) -> UInt32? {
    guard let getWindow else { return nil }
    var number: UInt32 = 0
    guard getWindow(element, &number) == .success, number != 0 else { return nil }
    return number
  }

  /// The element of an app with this element id, or nil: the symbol is missing, or the
  /// app has no such element. Any kind of element can come back, not only windows.
  func element(pid: Int32, id: UInt64) -> AXUIElement? {
    guard let elementFromToken else { return nil }
    return elementFromToken(Self.token(pid: pid, id: id) as CFData)?.takeRetainedValue()
  }

  /// The 20 bytes of the token: Int32 pid, Int32 0, UInt32 0x636f636f, UInt64 element id.
  static func token(pid: Int32, id: UInt64) -> Data {
    var data = Data(count: 20)
    data.withUnsafeMutableBytes { bytes in
      bytes.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
      bytes.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
      bytes.storeBytes(of: UInt32(0x636f_636f), toByteOffset: 8, as: UInt32.self)
      bytes.storeBytes(of: id, toByteOffset: 12, as: UInt64.self)
    }
    return data
  }
}
