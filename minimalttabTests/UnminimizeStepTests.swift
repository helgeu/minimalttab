import XCTest

@testable import minimalttab

/// Runs the real wiring of `UnminimizeStep` (the one that `AppWorker` uses) with fake effects.
final class UnminimizeStepTests: XCTestCase {
  private final class Fake {
    var log: [String] = []
    var staleSignals = 0
    var clock = 0
    /// Each read takes the next value. The last one repeats.
    var reads: [Bool?]
    /// A wait that ends by a signal advances the clock by this many ms; nil: the whole time.
    var signalAfter: Int?

    init(reads: [Bool?]) { self.reads = reads }

    var ports: UnminimizePorts {
      UnminimizePorts(
        takeSignal: { [self] in
          guard staleSignals > 0 else { return false }
          staleSignals -= 1
          log.append("take")
          return true
        },
        unminimize: { [self] in log.append("unminimize") },
        readMinimized: { [self] in
          log.append("read")
          return reads.count > 1 ? reads.removeFirst() : reads[0]
        },
        waitForSignal: { [self] milliseconds in
          log.append("wait \(milliseconds)")
          clock += min(milliseconds, signalAfter ?? milliseconds)
        },
        nowMilliseconds: { [self] in clock })
    }
  }

  func testDrainsStaleSignalsThenUnminimizesThenReadsTheState() {
    let fake = Fake(reads: [false])
    fake.staleSignals = 2
    _ = UnminimizeStep.run(fake.ports, subscribed: true)
    XCTAssertEqual(fake.log, ["take", "take", "unminimize", "read"])
  }

  func testStaleSignalsAreGoneBeforeTheWindowIsUnminimized() {
    let fake = Fake(reads: [false])
    fake.staleSignals = 3
    _ = UnminimizeStep.run(fake.ports, subscribed: true)
    XCTAssertEqual(fake.staleSignals, 0)
    XCTAssertEqual(fake.log.firstIndex(of: "unminimize"), 3)
  }

  func testNotMinimizedAfterTheCallIsDoneAtOnce() {
    let fake = Fake(reads: [false])
    let result = UnminimizeStep.run(fake.ports, subscribed: true)
    XCTAssertEqual(result, UnminimizeResult(outcome: .done, milliseconds: 0))
  }

  func testSubscribedWaitEndsEarlyOnASignal() {
    let fake = Fake(reads: [true, false])
    fake.signalAfter = 120
    let result = UnminimizeStep.run(fake.ports, subscribed: true)
    XCTAssertEqual(fake.log, ["unminimize", "read", "wait 500", "read"])
    XCTAssertEqual(result, UnminimizeResult(outcome: .done, milliseconds: 120))
  }

  func testSubscribedWaitThatGetsNoSignalTimesOutAfterOneWait() {
    let fake = Fake(reads: [true])
    let result = UnminimizeStep.run(fake.ports, subscribed: true)
    XCTAssertEqual(fake.log.filter { $0.hasPrefix("wait") }, ["wait 500"])
    XCTAssertEqual(result, UnminimizeResult(outcome: .timedOut, milliseconds: 500))
  }

  func testWithoutSubscriptionTheWaitReadsInSlicesUntilTheBound() {
    let fake = Fake(reads: [true])
    let result = UnminimizeStep.run(fake.ports, subscribed: false)
    XCTAssertEqual(
      fake.log.filter { $0.hasPrefix("wait") }, Array(repeating: "wait 50", count: 10))
    XCTAssertEqual(result, UnminimizeResult(outcome: .timedOut, milliseconds: 500))
  }

  func testWithoutSubscriptionTheWaitEndsAtTheFirstSliceThatReadsNotMinimized() {
    let fake = Fake(reads: [true, true, false])
    let result = UnminimizeStep.run(fake.ports, subscribed: false)
    XCTAssertEqual(fake.log, ["unminimize", "read", "wait 50", "read", "wait 50", "read"])
    XCTAssertEqual(result, UnminimizeResult(outcome: .done, milliseconds: 100))
  }

  func testFailedReadEndsTheWait() {
    let fake = Fake(reads: [nil])
    let result = UnminimizeStep.run(fake.ports, subscribed: false)
    XCTAssertEqual(result.outcome, .done)
    XCTAssertFalse(fake.log.contains { $0.hasPrefix("wait") })
  }
}
