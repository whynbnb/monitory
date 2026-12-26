# Privilege model

**English** | [简体中文](../zh/privileges.md)

[Back to README](../../README.md)

Monitory works under normal permissions, but reading and managing processes owned by other UIDs requires an elevation channel. At startup and on refresh, `PrivilegeManager` probes every channel and automatically activates the highest-priority ready channel.

## Channels and priority

| Channel | Level | Ready when | How it runs commands |
|---|---|---|---|
| Dhizuku | 5 | Dhizuku is installed, initialized, and permission granted | `Dhizuku.newProcess(["sh", "-c", command])` |
| Root | 4 | An authorized `su` binary is found | `su -c command` |
| Shizuku | 2 | Shizuku binder is running and permission granted | `IShizukuService.newProcess(["sh", "-c", command])` |
| ADB | 2 | TCP connection to `127.0.0.1:5555` succeeds | Minimal adb protocol client (`CNXN` / `AUTH` / `OPEN shell:`) |
| Normal | 0 | Always | Local `libc` calls and `/proc`, `/sys` reads only |

The numeric levels above match the Kotlin providers. `PrivilegeManager` sorts ready providers by descending level and uses the first one; Shizuku precedes ADB in declaration order, so it wins their tie. Effective priority is **Dhizuku → Root → Shizuku → ADB → Normal**. The active channel is shown on the **Privileges** page, along with the probe state of every channel.

### Fallback behavior

- If no channel is ready, the app remains fully usable in normal mode: hardware information is mostly readable, and process listing is limited by the Android sandbox.
- Permission errors and failed probes never block startup; the status page reports the reason for each unavailable channel.
- When a channel becomes ready (for example after granting Shizuku permission), tap **Refresh** on the Privileges page or reopen the app.

## Channel setup

### Shizuku (recommended)

1. Install [Shizuku](https://shizuku.rikka.app/) (`moe.shizuku.privileged.api`).
2. Start the Shizuku service following its instructions (wireless debugging or root).
3. Open Monitory's **权限 / Privileges** page and tap **Request authorization**.
4. Allow the permission dialog. Once granted, commands execute as shell (`uid=2000`), which is enough to list and manage other processes with `ps`, `kill`, and `am force-stop`.

Shizuku API version: `dev.rikka.shizuku:api:13.1.5` and `provider:13.1.5`. Permissions are requested through `Shizuku.requestPermission` and the result is delivered to `MainActivity`'s listener.

### Dhizuku

1. Install Dhizuku (`com.rosan.dhizuku`) and set Monitory as Device Owner or Profile Owner following Dhizuku's setup.
2. Open the Privileges page and request authorization.
3. After authorization, Kotlin uses `Dhizuku.newProcess` to run shell commands.

Dhizuku-API version: `io.github.iamr0s:Dhizuku-API:2.6.0` (requires `compileSdk 37`).

### Root

No setup in the app. `RootProvider` checks common `su` paths (`/system/bin/su`, `/system/xbin/su`, `/sbin/su`, `/su/bin/su`, `/magisk/.core/bin/su`, `/debug_ramdisk/su`) and verifies `su -c id` reports `uid=0`. Grant the root prompt when requested.

### ADB

Monitory includes a small adb protocol client that connects to `127.0.0.1:5555`:

1. Enable adb over TCP on the device, typically by running `adb tcpip 5555` from a computer (wireless debugging or USB connection).
2. On the first use, the app generates a 2048-bit RSA key pair. The public key can be copied from the Privileges page (`adbPublicKey` channel method).
3. Add that public key line to `~/.android/adb_keys` on the computer, or to `/data/misc/adb/adb_keys` on the device, then reconnect.
4. The app authenticates using `AUTH` signatures and executes commands through `OPEN shell:<command>`.

The ADB client implements only the subset needed for shell commands (`CNXN`, `AUTH`, `OPEN`, `OKAY`, `WRTE`, `CLSE`) and targets port 5555 on localhost.

### Normal permissions

No configuration is required. The app uses `libc`/Rust and public Android APIs to read:

- CPU, memory, storage, battery, network, and system properties from `/proc` and `/sys`
- Display metrics from `WindowManager`
- Installed package metadata and icons through `PackageManager` (with `QUERY_ALL_PACKAGES`)

Manifest permissions: `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `BATTERY_STATS`, `QUERY_ALL_PACKAGES`. The Shizuku provider is registered in the manifest with `INTERACT_ACROSS_USERS_FULL` as required by the library.

## Elevated operations

Once a channel is active:

- **Process table** — `ps -A -o PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,%CPU,NAME,ARGS` with fallbacks for older toybox versions; output is validated as a process table and parsed/merged in Rust.
- **Process detail** — `/proc/<pid>/status`, `cmdline`, and `oom_score_adj`.
- **Terminate** — `kill -<signal> <pid>`; force-stop — `am force-stop <package>`.

PIDs below 2 are rejected by the kill API. Operations that fail due to missing permission are reported back to the UI.

## Normal mode limitations

- Other apps' processes are hidden or missing fields such as command line and memory because of Android's UID isolation.
- Ending other apps' processes and `am force-stop` are unavailable without elevation.
- Some `/proc` or `/sys` hardware files may be unreadable on newer Android releases; the UI shows 0 or an empty value in that case.
