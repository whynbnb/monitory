# Architecture

**English** | [简体中文](../zh/architecture.md)

[Back to README](../../README.md)

## Overview

Monitory is split into three layers:

| Layer | Technology | Responsibility |
|---|---|---|
| UI and state | Flutter / Dart, Riverpod | Pages, adaptive layouts, polling timers, decoded icon cache |
| Native core | Rust (`monitory_core`) | `/proc` and `/sys` parsing, CPU delta calculation, hardware collection |
| Android bridge | Kotlin | Privilege channels, shell execution, package/icon APIs, display metrics |

Flutter talks to Rust through **flutter_rust_bridge 2.13.0** (generated bindings in `lib/src/rust/`) and to Kotlin through two `MethodChannel`s:

- `me.whynbnb.monitory/priv` — status, command execution, process table, kill, permission requests, ADB public key, installed apps, app icons, app enabled state.
- `me.whynbnb.monitory/sys` — display metrics.

## Directory layout

```text
lib/
  main.dart                      Entry point; initializes RustLib and ProviderScope
  src/
    app.dart                     RootShell adaptive navigation
    core/native_bridge.dart      MethodChannel bridge and status models
    state/app_state.dart         Riverpod providers and polling timers
    state/icon_state.dart        Decoded ui.Image icon cache
    ui/                          Dashboard, process, hardware, privilege pages
    ui/theme.dart, widgets.dart  Theme, breakpoints, shared components
    util/format.dart             Size/rate/time formatting
    rust/                        Generated flutter_rust_bridge bindings
rust/
  src/lib.rs                     Crate entry
  src/proc.rs                    Process parsing, CPU deltas, elevated table merge
  src/hardware.rs                CPU / memory / storage / battery / network / system
  src/api.rs                     FFI surface exposed to Dart
  src/privs.rs                   Privilege-level constants and capability model
android/app/src/main/kotlin/me/whynbnb/monitory/
  MainActivity.kt                Channel setup, Shizuku permission callback, display info
  priv/PrivilegeManager.kt       Provider probing, priority selection, channel dispatch
  priv/Shell.kt                  ShellProvider interface and process runner
  priv/RootProvider.kt           su execution
  priv/DhizukuProvider.kt        Device Owner execution
  priv/ShizukuProvider.kt        Shizuku remote process execution
  priv/AdbProvider.kt            Minimal adb protocol client (TCP)
  priv/IconStore.kt              App icon extraction and two-level cache
scripts/
  build_apk.sh, build_rust.sh    Build helpers
  gen_icons.swift                macOS icon generator
design/                          Icon master and store icon
test/layout_test.dart            Multi-size widget layout regression tests
```

## Data flow

### Processes

1. Every 2 seconds (`kUiFastMs = 2000`), Dart's `ProcessMonitor` checks the active privilege channel.
2. If elevated, it requests `processTable` over the `priv` channel. Kotlin runs `ps -A -o ...` through the active provider, trying several column sets for toybox compatibility (`TCNT` thread count is requested and duplicate thread rows are merged by PID).
3. Rust parses the table via `parse_process_table`.
4. Rust `scan_processes(elevated)` reads local `/proc`, computes per-process CPU usage from previous total CPU time deltas, computes per-core and overall usage, merges the elevated table with local data (`merge_processes`), and returns a `ProcessSnapshot`.
5. Polling pauses when the app goes to the background and resumes on return.

Under normal permissions only the local `/proc` view is used, and sandbox restrictions apply.

### Hardware

`HardwareMonitor` polls every 2 seconds (display metrics arrive separately from Kotlin). Rust's `hardware_snapshot()` collects:

- CPU model, topology, governor, frequency range and per-core frequencies, load averages, temperature
- Memory including swap and ZRAM
- Mounted filesystems and usage
- Battery status, health, capacity, temperature, voltage, current
- Network interfaces with addresses, MAC, speed, and byte counters
- System properties through `__system_property_get` on Android (environment fallback on desktop for tests)

## UI structure

Pages are kept alive inside an `IndexedStack`:

- **总览 / Dashboard** — overall status, CPU/memory charts, top CPU processes, storage/network/battery summary
- **进程 / Processes** — collapsible summary/search/filter header, process list, detail view
- **硬件 / Hardware** — device card and grouped hardware sections
- **权限 / Privileges** — active provider, available channel cards, usage instructions

### Responsive breakpoints

Defined in `lib/src/ui/widgets.dart` (`Breakpoints`):

| Width | Navigation | Content |
|---|---|---|
| `< 600dp` | Bottom `NavigationBar` | Single column; process detail opens as a bottom sheet |
| `≥ 600dp` | Left `NavigationRail` | Single column |
| `≥ 840dp` | `NavigationRail` | Two-column pages; process page uses a list + detail two-pane split |
| `≥ 1200dp` | Extended rail with brand text | Same two-column layout; content constrained to 1440dp and centered |

On wide screens with limited height (for example a landscape phone), the rail brand header is hidden to avoid overflow. `ContentWidth` limits and centers wide content.

### Process page details

- The header collapses when the list scrolls below the top and expands only when scrolled back to the top (`offset <= 2.0`), using `AnimatedSize`.
- Scope filter is tri-state: **All** / **Apps** (UID ≥ 10000) / **System** (non-kernel UID < 10000). Kernel threads are controlled by a separate toggle.
- On wide screens, selecting a row highlights it and shows the detail in the right pane; the detail refreshes with the latest snapshot. On narrow screens the same detail view is shown in a constrained modal bottom sheet.

### Icon caching

- Native `IconStore`: memory `LruCache` plus disk cache at `<cacheDir>/icons/<uid>.png`, 96px PNG, 8MB LRU disk cap, returned as a base64 data URL.
- Dart `IconRepository`: caches decoded `ui.Image` objects (up to 320 entries), deduplicates concurrent requests, and disposes evicted images.

## Tests

- `test/layout_test.dart` renders all four pages with fake providers at 412×915, 1280×800, 960×600, 1024×768, 915×412, and 700×800, checks navigation form, process selection interaction, and overflow exceptions.
- Rust unit tests cover `/proc` stat parsing, toybox `ps` parsing, deduplication, and merge behavior.
