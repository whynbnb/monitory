# 构建

[English](../en/building.md) | **简体中文**

[返回 README](../../README.zh-CN.md)

## 环境要求

- Flutter，Dart SDK `^3.13.5`（开发环境为 Flutter 3.50.1）
- Rust 工具链及 Android target：
  - `aarch64-linux-android`
  - `armv7-linux-androideabi`
  - `x86_64-linux-android`
- `cargo-ndk`
- Android SDK（compile SDK 37、build tools）与 NDK `28.2.13676358`
- JDK 17
- `flutter_rust_bridge_codegen` 2.13.0（仅修改 Rust 接口时需要）

项目工具链版本：Gradle 9.3.1、Android Gradle Plugin 9.1.1、Kotlin 2.4.0、`flutter_rust_bridge` 2.13.0、`flutter_riverpod` ^3.4.3。Android 配置为 `minSdk 24`、`compileSdk 37`，Java / Kotlin 17。

## 工具链准备

```bash
cargo install cargo-ndk
cargo install flutter_rust_bridge_codegen --version 2.13.0
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
flutter pub get
```

配置 `ANDROID_HOME` 与 `ANDROID_NDK_HOME`（或通过 Android Studio 安装 NDK）。未设置 `ANDROID_NDK_HOME` 时，`scripts/build_rust.sh` 会尝试在 `$ANDROID_HOME/ndk` 下选择最新版本。

## 打包 APK

一键脚本：

```bash
./scripts/build_apk.sh release     # 仅 arm64 的 release APK
./scripts/build_apk.sh release arm64
./scripts/build_apk.sh split       # 按 ABI 拆分的 release APK
./scripts/build_apk.sh debug       # debug 包
```

`build_apk.sh` 先编译 Rust 动态库，再调用 `flutter build apk`。若仓库根目录存在 `.buildenv`，脚本会在构建前加载它。

产物路径：

```text
build/app/outputs/flutter-apk/app-release.apk
```

分步构建：

```bash
./scripts/build_rust.sh release    # 生成 .so 到 android/app/src/main/jniLibs
flutter build apk --release        # 或 flutter build apk --release --split-per-abi
```

`build_rust.sh` 执行 `cargo ndk --platform 24 -t arm64-v8a -t armeabi-v7a -t x86_64 -o android/app/src/main/jniLibs build`。release 配置启用 LTO、体积优化与符号剥离。

## 重新生成 Rust 绑定

FFI 接口定义在 `rust/src/api.rs`，通过 `flutter_rust_bridge` 暴露给 Dart。修改 Rust 公共类型或函数后执行：

```bash
flutter_rust_bridge_codegen generate
```

配置位于 `flutter_rust_bridge.yaml`（`rust_input: crate::api`、`rust_root: rust/`、`dart_output: lib/src/rust`）。

## 测试与静态检查

```bash
flutter test --no-pub            # Widget 测试，含 test/layout_test.dart
flutter analyze --no-pub
cd rust && cargo test            # Rust 单元测试
```

`test/layout_test.dart` 使用假 Provider，在六种窗口尺寸（手机竖屏、平板、横屏手机、折叠屏）下校验四个页面及进程选择交互。

## Release 签名

当前 Android Gradle 配置为 release 构建使用 debug 签名配置，便于本机测试。正式分发前请替换为自己的 keystore 配置。Gradle 中目前未启用代码压缩与资源压缩。

## 本机配置与代理约定

本仓库刻意**不包含任何代理或镜像配置**（没有阿里云 / 华为镜像，也没有提交进仓库的 `systemProp.*` 代理配置）。

如需使用本机代理或自定义 SDK 路径，请放在未跟踪文件中：

- 在仓库根目录创建 `.buildenv`（已被 gitignore 忽略），导出 `GRADLE_OPTS`、`ANDROID_HOME`、`ANDROID_NDK_HOME` 等变量。`build_apk.sh` 与 `build_rust.sh` 会自动加载。
- 或在 shell / `~/.gradle/gradle.properties` 中设置 `GRADLE_OPTS`，例如 `-Dhttps.proxyHost=... -Dhttps.proxyPort=...`；如需直连某些域名（如 `dl.google.com`），可通过 `-Dhttp.nonProxyHosts=...` 排除。

请勿提交本机专属网络或镜像配置。

## 应用图标

图标资源由 macOS 上的 `scripts/gen_icons.swift` 生成（Swift + CoreGraphics，无第三方依赖）。详见 [应用图标](icons.md)：

```bash
swift scripts/gen_icons.swift
```
