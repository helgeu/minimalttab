/// How a window that only the private call gave is brought to the front.
///
/// Stage 1 is the normal focus plan (raise, main, frontmost, then `activate()`). For an app
/// with several windows that is not enough: macOS switches the Space, shows the app, and at
/// the end of the Space animation makes the old app front again. Stage 2 runs as soon as
/// the window is on screen and sets focus again. The plan checks the result and tries again.
///
/// This type decides only. The shell polls the window list, runs the AX steps, and reads
/// the result; it feeds each answer back and does what the returned action says.
struct HiddenFocusPlan: Equatable {
  static let pollIntervalMilliseconds = 15
  /// Wait this long for the window to show. Then run stage 2 anyway.
  static let showLimitMilliseconds = 400
  /// Time for the focus to settle before it is read back.
  static let verifyDelayMilliseconds = 150
  static let retryGapMilliseconds = 150
  static let maximumAttempts = 3

  enum Action: Equatable {
    /// Look again at the window list after this delay.
    case pollWindow(afterMilliseconds: Int)
    /// Run stage 2 (attempt number from 1) after this delay, then call `stageTwoRan`.
    case runStageTwo(attempt: Int, afterMilliseconds: Int)
    /// Read the focus back after this delay and call `verified`.
    case verify(afterMilliseconds: Int)
    case finish(Outcome)
  }

  enum Outcome: Equatable {
    case focused(attempts: Int)
    case gaveUp(attempts: Int)
  }

  private enum Phase: Equatable {
    case waitingForWindow(elapsedMilliseconds: Int)
    case runningStageTwo(attempt: Int)
    case verifying(attempt: Int)
    case finished
  }

  private var phase: Phase = .waitingForWindow(elapsedMilliseconds: 0)

  /// The first action, after stage 1 started.
  var first: Action { .pollWindow(afterMilliseconds: Self.pollIntervalMilliseconds) }

  /// The window list was read. `onScreen` is true when it holds the window as on screen.
  mutating func windowPolled(onScreen: Bool) -> Action {
    guard case .waitingForWindow(let elapsed) = phase else { return .finish(.gaveUp(attempts: 0)) }
    let next = elapsed + Self.pollIntervalMilliseconds
    if onScreen || next >= Self.showLimitMilliseconds {
      phase = .runningStageTwo(attempt: 1)
      return .runStageTwo(attempt: 1, afterMilliseconds: 0)
    }
    phase = .waitingForWindow(elapsedMilliseconds: next)
    return .pollWindow(afterMilliseconds: Self.pollIntervalMilliseconds)
  }

  /// Stage 2 ran.
  mutating func stageTwoRan() -> Action {
    guard case .runningStageTwo(let attempt) = phase else { return .finish(.gaveUp(attempts: 0)) }
    phase = .verifying(attempt: attempt)
    return .verify(afterMilliseconds: Self.verifyDelayMilliseconds)
  }

  /// The focus was read back. `isFocused` is true when the focused window of the app is the
  /// window and the app is frontmost.
  mutating func verified(_ isFocused: Bool) -> Action {
    guard case .verifying(let attempt) = phase else { return .finish(.gaveUp(attempts: 0)) }
    if isFocused {
      phase = .finished
      return .finish(.focused(attempts: attempt))
    }
    guard attempt < Self.maximumAttempts else {
      phase = .finished
      return .finish(.gaveUp(attempts: attempt))
    }
    phase = .runningStageTwo(attempt: attempt + 1)
    return .runStageTwo(attempt: attempt + 1, afterMilliseconds: Self.retryGapMilliseconds)
  }
}
