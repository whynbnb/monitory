# 权限模型

[English](../en/privileges.md) | **简体中文**

[返回 README](../../README.zh-CN.md)

析微在普通权限下即可使用，但读取与管理其它 UID 的进程需要提权通道。应用启动及刷新时会探测全部通道，并自动启用优先级最高的就绪通道。

## 通道与优先级

| 通道 | 等级 | 就绪条件 | 执行方式 |
|---|---|---|---|
| Dhizuku | 5 | Dhizuku 已安装、已初始化且已授权 | `Dhizuku.newProcess(["sh", "-c", command])` |
| Root | 4 | 找到已授权的 `su` | `su -c command` |
| Shizuku | 2 | Shizuku binder 正在运行且已授权 | `IShizukuService.newProcess(["sh", "-c", command])` |
| ADB | 2 | 能连接到 `127.0.0.1:5555` | 最小 adb 协议客户端（`CNXN` / `AUTH` / `OPEN shell:`） |
| 普通权限 | 0 | 始终可用 | 仅本地 `libc` 调用与 `/proc`、`/sys` 读取 |

以上等级与 Kotlin Provider 实现一致。`PrivilegeManager` 按等级降序选择首个就绪通道；Shizuku 在声明顺序上先于 ADB，因此同等级时优先 Shizuku。实际优先级为 **Dhizuku → Root → Shizuku → ADB → 普通权限**。当前生效通道及各通道探测状态显示在「权限」页。

### 降级策略

- 没有任何通道就绪时，应用仍可正常使用：绝大部分硬件信息可读，进程列表受 Android 沙箱限制。
- 权限错误或探测失败不会阻止启动；状态页会说明每个通道不可用的原因。
- 通道就绪后（例如刚授予 Shizuku 权限），在权限页点击「刷新」或重新打开应用即可生效。

## 各通道配置

### Shizuku（推荐）

1. 安装 [Shizuku](https://shizuku.rikka.app/)（`moe.shizuku.privileged.api`）。
2. 按 Shizuku 引导启动服务（无线调试或 Root）。
3. 打开析微的「权限」页，点击「请求授权」。
4. 在弹窗中允许。授权后以 shell（`uid=2000`）执行命令，足以通过 `ps`、`kill`、`am force-stop` 查看和管理其它进程。

Shizuku 依赖版本：`dev.rikka.shizuku:api:13.1.5` 与 `provider:13.1.5`。权限请求通过 `Shizuku.requestPermission` 发起，结果回传至 `MainActivity` 的监听器。

### Dhizuku

1. 安装 Dhizuku（`com.rosan.dhizuku`），按其引导将析微设为 Device Owner 或 Profile Owner。
2. 在权限页请求授权。
3. 授权后 Kotlin 通过 `Dhizuku.newProcess` 执行 shell 命令。

Dhizuku-API 版本：`io.github.iamr0s:Dhizuku-API:2.6.0`（要求 `compileSdk 37`）。

### Root

应用内无需配置。`RootProvider` 会检查常见 `su` 路径（`/system/bin/su`、`/system/xbin/su`、`/sbin/su`、`/su/bin/su`、`/magisk/.core/bin/su`、`/debug_ramdisk/su`），并通过 `su -c id` 是否包含 `uid=0` 验证授权。按系统提示允许即可。

### ADB

析微内置一个小型 adb 协议客户端，连接 `127.0.0.1:5555`：

1. 通过电脑执行 `adb tcpip 5555` 开启设备上的 adb TCP 端口（可配合无线调试或 USB 连接）。
2. 首次使用时应用会生成 2048 位 RSA 密钥对；公钥可在权限页复制（`adbPublicKey` 通道方法）。
3. 将该公钥行写入电脑的 `~/.android/adb_keys`，或设备的 `/data/misc/adb/adb_keys`，然后重新连接。
4. 应用通过 `AUTH` 签名完成鉴权，再通过 `OPEN shell:<command>` 执行命令。

ADB 客户端仅实现 shell 命令所需的最小协议子集（`CNXN`、`AUTH`、`OPEN`、`OKAY`、`WRTE`、`CLSE`），目标为本机 5555 端口。

### 普通权限

无需配置。应用通过 `libc`/Rust 与公开 Android API 读取：

- `/proc` 与 `/sys` 中的 CPU、内存、存储、电池、网络与系统属性
- `WindowManager` 中的屏幕参数
- `PackageManager` 提供的已安装包信息与应用图标（配合 `QUERY_ALL_PACKAGES`）

Manifest 权限：`INTERNET`、`ACCESS_NETWORK_STATE`、`ACCESS_WIFI_STATE`、`BATTERY_STATS`、`QUERY_ALL_PACKAGES`。Manifest 中按库要求注册了 Shizuku Provider（`INTERACT_ACROSS_USERS_FULL`）。

## 提权后的操作

通道激活后支持：

- **进程表** — `ps -A -o PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,%CPU,NAME,ARGS`，并为旧版 toybox 准备多组降级列名；输出会校验是否为进程表，再由 Rust 解析合并。
- **进程详情** — `/proc/<pid>/status`、`cmdline`、`oom_score_adj`。
- **结束进程** — `kill -<signal> <pid>`；强制停止 — `am force-stop <package>`。

结束进程接口拒绝 PID 小于 2 的目标。因权限不足导致的操作失败会回传给界面提示。

## 普通权限限制

- 受 Android UID 隔离限制，其它应用进程可能不可见，或缺少命令行、内存等字段。
- 未提权时无法结束其它应用进程，也无法执行 `am force-stop`。
- 新版本 Android 上部分 `/proc`、`/sys` 硬件文件可能不可读，界面会显示 0 或空值。
