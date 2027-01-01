import AppKit
import ApplicationServices
import Foundation

private let usageText =
  "usage: mtte2e capture|trusted|fixture|modifiers|keys|dump-window|front|input-counts|"
  + "interference|windows|cg-windows|ax-record|offspace-probe|fullscreen-exit-probe|activate|"
  + "menu-item|menu-state|status-item|top-window|panel-speed|close-windows"

typealias Command = ([String]) throws -> Void

func run(_ args: [String]) throws {
  guard let command = args.first else { throw Failure(message: usageText) }
  let commands: [String: Command] = [
    "capture": runCapture,
    "trusted": runTrusted,
    "fixture": runFixture,
    "modifiers": runModifiers,
    "keys": runKeys,
    "dump-window": runDumpWindow,
    "front": runFront,
    "input-counts": runInputCounts,
    "interference": runInterference,
    "windows": runWindows,
    "cg-windows": runCGWindows,
    "ax-record": runAXRecord,
    "offspace-probe": offspaceProbe,
    "fullscreen-exit-probe": fullscreenExitProbe,
    "activate": runActivate,
    "menu-item": runMenuItem,
    "menu-state": runMenuState,
    "status-item": runStatusItem,
    "top-window": runTopWindow,
    "panel-speed": runPanelSpeed,
    "close-windows": runCloseWindows,
  ]
  guard let handler = commands[command] else {
    throw Failure(message: "unknown command: \(command)")
  }
  try handler(Array(args.dropFirst()))
}
