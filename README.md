<p align="center">
  <img src="design/play_store_icon_512.png" width="132" alt="Monitory app icon" />
</p>

# 析微 · Monitory

> Vibe-coded with DeepSeek V4.1 Flash 1214 / OpenCode / HITL

**English** | [简体中文](README.zh-CN.md)

Monitory (析微) is an Android task manager and hardware inspector that works without root. It combines live process monitoring, detailed hardware information, and a compact status dashboard in a Material 3 interface that adapts to phones and tablets. Elevation through Root, Dhizuku, Shizuku, or ADB is detected automatically; when none is available, the app falls back to normal permissions.

## Features

- **Process management** — process list with CPU, memory, state, nice value, and OOM bucket; sort by CPU / memory / name / PID / threads; tri-state scope filter (All / Apps / System), search, and a separate kernel-thread toggle. Supports SIGTERM, SIGKILL, and force-stop by package name, plus raw `/proc/<pid>` details and cached app icons.
- **Hardware information** — system, CPU, memory, storage, battery, network interfaces, and display metrics. Copy all hardware information at once.
- **Monitoring dashboard** — live CPU and memory curves (about two minutes of history), top CPU processes, and storage / network / battery overview.
- **Automatic elevation** — probes available privilege channels and picks the highest-priority ready one; falls back gracefully to normal permissions.
- **Adaptive UI** — Material 3 light/dark theme, collapsible process header on scroll, bottom navigation on phones, and navigation rail with two-column / two-pane layouts on tablets.

## Privilege channels

| Channel | Requirement | Notes |
|---|---|---|
| Dhizuku | Device Owner / Profile Owner via Dhizuku | Highest priority when ready |
| Root | Authorized `su` | Detected automatically |
| Shizuku | Installed and running Shizuku service | Runs commands as shell (uid 2000) |
| ADB | Local adbd reachable at `127.0.0.1:5555` | Uses app-generated RSA key; see docs |
| Normal | No setup | Reads local `/proc`, `/sys`, and public Android APIs |

See [Privilege model](docs/en/privileges.md) for setup steps and implementation details. Elevation is required to view or manage processes owned by other UIDs.

## Build

```bash
# Release APK for arm64 (default convenience script)
./scripts/build_apk.sh release arm64
```

The output is written to `build/app/outputs/flutter-apk/app-release.apk`. See [Building](docs/en/building.md) for toolchain prerequisites, split builds, code generation, tests, and local proxy configuration.

## Documentation

| English | 中文 | Contents |
|---|---|---|
| [Architecture](docs/en/architecture.md) | [架构](docs/zh/architecture.md) | Layers, data flow, UI structure, and layouts |
| [Privilege model](docs/en/privileges.md) | [权限模型](docs/zh/privileges.md) | Channel priority, fallback, and per-channel setup |
| [Building](docs/en/building.md) | [构建](docs/zh/building.md) | Dependencies, build scripts, tests, signing, proxy policy |
| [App icon](docs/en/icons.md) | [应用图标](docs/zh/icons.md) | Icon assets, Android spec compliance, regeneration |

## Notes

- Under normal permissions, the Android sandbox limits process visibility to this app and processes sharing its UID; missing command lines or memory fields for other processes are expected.
- Ending other apps' processes and `am force-stop` require an elevation channel.
- Release builds currently use the debug signing config. Configure your own release keystore before distributing the APK.
- This repository intentionally contains no proxy or mirror configuration. Keep machine-specific network settings in environment variables or `~/.gradle/gradle.properties`.

## License

Monitory is free software licensed under the [GNU General Public License v3.0](LICENSE) (GPL-3.0). See [LICENSE](LICENSE) for the full text.
