/// Which image the menu bar item shows.
enum StatusIcon: Equatable {
  /// The bundled dog face template image.
  case dog
  /// The system symbol `rectangle.on.rectangle`, used when the dog image fails to load.
  case fallbackSymbol

  static func choose(dogLoaded: Bool) -> StatusIcon {
    dogLoaded ? .dog : .fallbackSymbol
  }
}
