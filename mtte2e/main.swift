import Foundation

/// Removes `name <value>` from `arguments` (anywhere) and returns the value.
func takeOption(_ name: String, from arguments: inout [String]) -> String? {
  guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
  let value = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
  return value
}

var arguments = Array(CommandLine.arguments.dropFirst())
requestedPid = takeOption("--pid", from: &arguments).flatMap { Int32($0) }
requestedField = takeOption("--field", from: &arguments)
ledgerPath = takeOption("--ledger", from: &arguments)
resultFile = takeOption("--result-file", from: &arguments)
if let path = takeOption("--app-pid-file", from: &arguments) {
  try? "\(getpid())\n".write(toFile: path, atomically: true, encoding: .utf8)
}

do {
  try run(arguments)
  finish(0)
} catch let failure as Failure {
  fail(failure.message)
} catch {
  fail("\(error)")
}
