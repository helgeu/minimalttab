# Architecture

This is the target design. Update it when a step changes the design.

## Principle: functional core, imperative shell

- **Core (pure):** value types and pure functions. It imports Foundation
  only (no AppKit, no AX), plus CoreGraphics for one geometry type
  (`UpdateDotPlacement`); it holds no globals and does no I/O. Unit tests cover
  all of it.
- **Shell (effects):** thin adapters that talk to macOS. They turn OS callbacks
  into core events and run the effects that the core returns. Keep logic out of
  them.

Data flows one way:

```
OS callback ──► Event ──► reduce(State, Event) ──► (State, [Effect]) ──► effect runner ──► OS
```

## Modules (folders under `minimalttab/`)

| Folder | Kind | Content |
|---|---|---|
| `Core/` | pure | `PermissionState`, `PermissionPane`, `Permission`; `SwitcherState`, `SwitcherEvent`, `SwitcherEffect`, `reduce`; `WindowInfo`; `MRUList` (touch, remove, reconcile); `WindowCache.orderedWindows`; window filter; `SwitcherList` (panel model, commit target; the panel list is `WindowCache.panelList(includeAppsWithoutWindows:)`: windows, then optional rows for apps without windows); `focusPlan`; `HiddenWindowScan`, `HiddenWindowState`, `HiddenFocusPlan` (scan plan, acceptance rule, per-app map, focus retry plan for windows that only the private call gives); seeding/merge functions; `Core/Telemetry/` (event values, log line format, diagnostics text) |
| `Shell/Hotkey/` | effect | `CGEventTap` adapter. Maps key events to `SwitcherEvent`. Decides only "swallow or pass". |
| `Shell/Windows/` | effect | AX enumeration, `AXObserver` setup, AX timeout, window cache store |
| `Shell/Private/` | effect | `PrivateAX.swift`: the only file that names a private symbol (`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`) or calls `dlsym`. It has a banner at the top and exposes the typed `PrivateAX` API. Only files that `scripts/private-symbols.txt` lists may do this; `scripts/check-private-symbols.sh` (run by `scripts/check-guards.sh`) enforces it |
| `Shell/Focus/` | effect | Unhide, un-minimize, raise, activate |
| `Shell/UI/` | effect | Status item menu, switcher `NSPanel`, row icon cache, About panel, display provider |
| `Shell/System/` | effect | Accessibility permission (`PermissionMonitor`), `SMAppService` login item, Sparkle updater (`Updater`) |
| `Shell/Telemetry/` | effect | `TelemetrySink` (the only `Logger` and `OSSignposter` user) and the decorators that record events (`docs/OBSERVABILITY.md`) |
| `App/` | wiring | App entry point. Builds the store and connects adapters. |

Tests live in `minimalttabTests/` and target `Core/` first.

## Code style rules

- Prefer `struct` and `enum`. Use `class` only when AppKit or a C callback
  needs a reference type.
- Use `let`. Make state changes by returning new values.
- Use `map`, `filter`, `reduce`, `compactMap` over loops that change state.
- Hold state in values, not in singletons. Pass dependencies in (initializers or
  function parameters). Protocols mark the core/shell seams.
- Effects are data (`enum SwitcherEffect`). The core never runs them.
- All UI and AX work is `@MainActor`. C callbacks hop to the main actor at once.
- Record telemetry only in decorators built at the composition root. See `docs/OBSERVABILITY.md`. Use no `print`. `Logger(` and `OSSignposter(` appear only in `Shell/Telemetry/`; `scripts/check-guards.sh` enforces it.
- Unwrap optionals safely (`guard let`, `if let`, `??`). Force unwraps are for tests only.

## Testing

- **Unit:** XCTest on `Core/`. Runs in `scripts/check.sh` and CI.
- **E2E:** `scripts/e2e.sh` uses the fixture app `mttFixture`, the helper
  `mtte2e` (keys, AX reads), and `minimalttab --dump-windows` (Debug only).
  It needs a GUI session and Device Control and Data Access. It is not in
  `check.sh`. An optional, non-required CI job can run it (`docs/TESTING.md`). `check.sh` only
  builds the harness targets.
- **Manual:** daily use of the app (dogfooding).
