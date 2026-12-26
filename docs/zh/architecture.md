# 架构

[English](../en/architecture.md) | **简体中文**

[返回 README](../../README.zh-CN.md)

## 总览

析微分三层：

| 层 | 技术 | 职责 |
|---|---|---|
| 界面与状态 | Flutter / Dart、Riverpod | 页面、自适应布局、轮询定时器、已解码图标缓存 |
| 原生内核 | Rust（`monitory_core`） | `/proc`、`/sys` 解析，CPU 差值计算，硬件采集 |
| Android 桥接 | Kotlin | 提权通道、shell 执行、包与图标 API、屏幕参数 |

Flutter 通过 **flutter_rust_bridge 2.13.0** 调用 Rust（生成绑定位于 `lib/src/rust/`），并通过两个 `MethodChannel` 调用 Kotlin：

- `me.whynbnb.monitory/priv` — 权限状态、命令执行、进程表、结束进程、权限请求、ADB 公钥、已安装应用、应用图标、应用启用状态。
- `me.whynbnb.monitory/sys` — 屏幕信息。

## 目录结构

```text
lib/
  main.dart                      入口；初始化 RustLib 与 ProviderScope
  src/
    app.dart                     RootShell 自适应导航
    core/native_bridge.dart      MethodChannel 桥与状态模型
    state/app_state.dart         Riverpod Provider 与轮询定时器
    state/icon_state.dart        已解码 ui.Image 图标缓存
    ui/                          总览 / 进程 / 硬件 / 权限页面
    ui/theme.dart, widgets.dart  主题、断点与公共组件
    util/format.dart             容量 / 速率 / 时间格式化
    rust/                        flutter_rust_bridge 生成绑定
rust/
  src/lib.rs                     Crate 入口
  src/proc.rs                    进程解析、CPU 差值、提权进程表合并
  src/hardware.rs                CPU / 内存 / 存储 / 电池 / 网络 / 系统
  src/api.rs                     暴露给 Dart 的 FFI 接口
  src/privs.rs                   权限等级常量与能力模型
android/app/src/main/kotlin/me/whynbnb/monitory/
  MainActivity.kt                通道注册、Shizuku 授权回调、屏幕信息
  priv/PrivilegeManager.kt       通道探测、优先级选择与请求分发
  priv/Shell.kt                  ShellProvider 接口与进程执行器
  priv/RootProvider.kt           su 执行
  priv/DhizukuProvider.kt        Device Owner 执行
  priv/ShizukuProvider.kt        Shizuku 远程进程执行
  priv/AdbProvider.kt            最小 adb 协议客户端（TCP）
  priv/IconStore.kt              应用图标提取与两级缓存
scripts/
  build_apk.sh, build_rust.sh    构建脚本
  gen_icons.swift                macOS 图标生成脚本
design/                          图标源图与商店图标
test/layout_test.dart            多尺寸布局回归测试
```

## 数据流

### 进程

1. Dart 的 `ProcessMonitor` 每 2 秒（`kUiFastMs = 2000`）检查当前生效的提权通道。
2. 已提权时通过 `priv` 通道请求 `processTable`。Kotlin 通过当前通道执行 `ps -A -o ...`，并按 toybox 兼容性尝试多组列名（请求 `TCNT` 线程数，重复的线程行按 PID 合并）。
3. Rust 通过 `parse_process_table` 解析进程表。
4. Rust `scan_processes(elevated)` 读取本地 `/proc`，基于上一次采样的 CPU 时间差计算各进程 CPU 占用、各核心与总体占用，并用 `merge_processes` 合并提权进程表与本地数据，返回 `ProcessSnapshot`。
5. 应用进入后台时暂停轮询，回到前台恢复。

普通权限下仅使用本地 `/proc` 视图，并受 Android 沙箱限制。

### 硬件

`HardwareMonitor` 每 2 秒轮询一次（屏幕参数由 Kotlin 单独提供）。Rust 的 `hardware_snapshot()` 采集：

- CPU 型号、拓扑、调频器、频率范围与各核心频率、负载、温度
- 内存（含 Swap 与 ZRAM）
- 各挂载点与容量使用率
- 电池状态、健康度、电量、温度、电压、电流
- 网络接口地址、MAC、速率与收发计数
- Android 上通过 `__system_property_get` 读取系统属性（桌面单测走环境变量兜底）

## 界面结构

四个页面保存在 `IndexedStack` 中：

- **总览** — 整体状态、CPU / 内存曲线、CPU 占用 TOP、存储 / 网络 / 电池概览
- **进程** — 可折叠的统计 / 搜索 / 筛选头部、进程列表、详情
- **硬件** — 设备卡片与分组硬件信息
- **权限** — 当前生效通道、可用通道卡片与使用说明

### 响应式断点

定义在 `lib/src/ui/widgets.dart`（`Breakpoints`）：

| 宽度 | 导航 | 内容 |
|---|---|---|
| `< 600dp` | 底部 `NavigationBar` | 单列；进程详情为底部弹层 |
| `≥ 600dp` | 左侧 `NavigationRail` | 单列 |
| `≥ 840dp` | `NavigationRail` | 页面双列；进程页为「左列表 + 右详情」双窗格 |
| `≥ 1200dp` | 展开式侧栏（含品牌文字） | 同上双列布局；内容最大宽度 1440dp 并居中 |

宽屏但高度有限时（如横屏手机）会隐藏侧栏顶部品牌，避免溢出。`ContentWidth` 负责限制并居中宽屏内容。

### 进程页细节

- 列表滚离顶部时头部折叠，仅在回到顶部（`offset <= 2.0`）时重新展开，使用 `AnimatedSize` 过渡。
- 范围筛选为三态：**全部** / **应用**（UID ≥ 10000）/ **系统**（非内核 UID < 10000）；内核线程由独立开关控制。
- 宽屏下点击行会高亮并选中右侧详情窗格中的进程，详情随最新快照刷新；窄屏使用底部弹层展示同一详情视图，并限制弹层宽度。

### 图标缓存

- 原生 `IconStore`：内存 `LruCache` + 磁盘缓存 `<cacheDir>/icons/<uid>.png`，96px PNG，磁盘上限 8MB 按 LRU 清理，通过 base64 data URL 返回。
- Dart `IconRepository`：缓存解码后的 `ui.Image`（最多 320 个），合并并发请求，淘汰时释放图片资源。

## 测试

- `test/layout_test.dart` 使用假数据在 412×915、1280×800、960×600、1024×768、915×412、700×800 下渲染四个页面，校验导航形态、进程选择交互与无溢出异常。
- Rust 单元测试覆盖 `/proc` stat 解析、toybox `ps` 解析、线程去重与合并逻辑。
