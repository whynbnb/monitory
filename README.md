# 析微 · Monitory

Android 平台的任务管理器与硬件信息查看器。
Flutter 负责界面，Rust 负责底层 `/proc`、`/sys` 数据采集，原生 Kotlin 负责提权通道桥接。

- 中文名：**析微**
- 英文名：**Monitory**
- 包名：`me.whynbnb.monitory`

## 功能

**进程管理**
- 进程 / 线程列表，CPU%、常驻内存、虚拟内存、状态、Nice、调度级别
- 按 CPU / 内存 / 名称 / PID / 线程排序，搜索与筛选（仅应用 / 内核线程）
- 结束进程（SIGTERM / SIGKILL）、按包名强制停止
- 进程详情：`/proc/<pid>/{status,cmdline,oom_score_adj}` 原文

**硬件信息**
- 系统：品牌、型号、SoC、内核、Android 版本、SDK、SELinux、开机时长、指纹
- CPU：型号、架构、核心数、调频器、频率范围、各核心实时频率与占用、负载、温度
- 内存：总量 / 已用 / 可用 / 缓存 / 缓冲 / Swap / ZRAM
- 存储：各挂载点容量与使用率
- 电池：状态、健康、电量、温度、电压、电流、满电 / 设计容量
- 网络：各接口 IP、MAC、速率、收发流量
- 显示：分辨率、密度、刷新率

**监控面板**
- CPU / 内存实时曲线（约 2 分钟）
- CPU 占用 TOP 排行
- 存储 / 网络 / 电池概览

## 权限模型

应用启动后会自动探测并按能力从高到低选择可用的提权通道，无可用通道时自动降级为普通权限：

| 通道 | 等级 | 说明 |
|------|------|------|
| Root | 4 | 检测到 `su` 且授权时使用 |
| Dhizuku | 3 | Device Owner / Profile Owner，经 `IDevicePolicyManager` |
| Shizuku | 2 | 以 shell(2000) 身份执行，装机门槛最低 |
| ADB | 1 | 连接本机 adbd（无线调试 / `adb tcpip`），RSA 鉴权 |
| 普通 | 0 | 仅读 `/proc`、`/sys` 与系统 API |

提权后可以看到并管理全部 uid 的进程；普通权限下仍能读取绝大部分硬件信息。

### 各通道使用方式

- **Shizuku**：安装 Shizuku 并按其引导启动服务，回到「权限」页点击「请求授权」。
- **Dhizuku**：设备已由 Dhizuku 设为本应用的 Device Owner 时可用，点击「请求授权」。
- **ADB**：开启「无线调试」或由电脑 `adb tcpip 5555`，在「权限」页查看本应用公钥并写入
  `~/.android/adb_keys`（或设备 `/data/misc/adb/adb_keys`）后即可使用。
- **Root**：自动检测，无需配置。

## 架构

```
lib/                     Flutter 界面
  main.dart              入口，初始化 Rust 运行时
  src/
    app.dart             底部导航壳
    core/native_bridge.dart  与 Kotlin 的 MethodChannel 桥
    state/app_state.dart Riverpod Provider（进程 / 硬件 / 权限）
    ui/                  总览 / 进程 / 硬件 / 权限 四个页面
    rust/                flutter_rust_bridge 生成的 Dart 绑定
rust/                    原生内核 (monitory_core)
  src/proc.rs            进程采集与解析
  src/hardware.rs        CPU / 内存 / 存储 / 电池 / 网络
  src/api.rs             暴露给 Dart 的接口
android/app/src/main/kotlin/me/whynbnb/monitory/
  MainActivity.kt        桥接入口，Shizuku 权限回调，屏幕信息
  priv/                  Root / Dhizuku / Shizuku / ADB 通道实现
```

## 构建

环境要求：Flutter 3.47+、Rust（含 `aarch64-linux-android` 等 target）、Android SDK + NDK。

工具链准备：

```bash
cargo install cargo-ndk
cargo install flutter_rust_bridge_codegen --version 2.13.0
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
flutter pub get
```

一键打包：

```bash
./scripts/build_apk.sh release     # 仅 arm64 的 release APK
./scripts/build_apk.sh split       # 按 ABI 拆分
./scripts/build_apk.sh debug       # debug 调试包
```

或分步：

```bash
./scripts/build_rust.sh release    # 编译 .so 到 android/app/src/main/jniLibs
flutter build apk --release
```

修改 Rust 接口后需重新生成绑定：

```bash
flutter_rust_bridge_codegen generate
```

> 注：本仓库的 `android/gradle.properties` 与 `android/settings.gradle.kts` 包含了一组
> 本机代理 / 镜像配置（用于 `maven.google.com` 不可直连的环境）。在其它网络环境下可删除
> `systemProp.*.proxy*` 这几行。

## 说明

- 普通权限下，受 Android 沙箱限制，只能看到本应用及同 uid 的进程信息；其它进程的
  命令行、内存等字段会缺失，属正常现象。
- 结束非本应用进程、`am force-stop` 等操作必须依赖提权通道。
