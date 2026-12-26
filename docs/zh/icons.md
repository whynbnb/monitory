# 应用图标

[English](../en/icons.md) | **简体中文**

[返回 README](../../README.zh-CN.md)

图标按照 Android 自适应图标规范设计。所有启动器密度、主题单色层、旧版图标与商店图标均由同一张源图（`design/icon_master.png`，1254×1254，背景色 `#02050A`）生成。

<p align="center">
  <img src="../../design/play_store_icon_512.png" width="160" alt="析微图标" />
</p>

## 源文件

| 路径 | 用途 |
|---|---|
| `design/icon_master.png` | 图标主图源文件（1254×1254，背景 `#02050A`） |
| `design/play_store_icon_512.png` | 512×512 商店图标，同时用于 README 展示 |
| `scripts/gen_icons.swift` | 生成脚本（macOS Swift + CoreGraphics，无第三方依赖） |

脚本以主图中主体的最小外接圆（1254×1254 源图中的圆心 `(627, 634.5)`、半径 `524.2` px）定位并缩放，使各尺寸产物构图一致。

## 重新生成

在 macOS 上于仓库根目录执行：

```bash
swift scripts/gen_icons.swift
# 或指定其它源图：
swift scripts/gen_icons.swift path/to/source.png
```

更换主图后，需要按新图构图调整 `scripts/gen_icons.swift` 中的圆心与半径常量；若背景色变化，还需更新 `android/app/src/main/res/values/colors.xml` 中的 `ic_launcher_background`。

## 生成的 Android 资源

### 自适应图标（API 26+）

- `res/mipmap-anydpi-v26/ic_launcher.xml`
- `res/mipmap-anydpi-v26/ic_launcher_round.xml`

二者均引用：

- `@color/ic_launcher_background`（`#02050A`，定义于 `res/values/colors.xml`）
- `@mipmap/ic_launcher_foreground` — 108dp 画布，主体收在 33dp 半径内，位于 66dp 安全区中，任意启动器遮罩（圆形、圆角方形、超椭圆等）都不会裁切主体
- `@mipmap/ic_launcher_monochrome` — Android 13+ 主题图标的白色 Alpha 剪影（由源图亮度生成，眼睛保持透明）

各密度前景层与单色层尺寸：

| 密度 | 画布（108dp） |
|---|---|
| mdpi | 108×108 |
| hdpi | 162×162 |
| xhdpi | 216×216 |
| xxhdpi | 324×324 |
| xxxhdpi | 432×432 |

### 旧版图标（API 24–25）

圆角方形 `ic_launcher.png`（圆角半径 20%）与圆形 `ic_launcher_round.png`，尺寸为 48、72、96、144、192 px（主体半径 0.45 × 尺寸）。

### Manifest

`AndroidManifest.xml` 同时声明了 `android:icon="@mipmap/ic_launcher"` 与 `android:roundIcon="@mipmap/ic_launcher_round"`。

## 说明

- 深色背景属于自适应图标背景层而非前景层，因此主题图标与任意遮罩都能正确渲染。
- 单色层在亮度 7 到 22 之间做平滑过渡，生成柔和的 Alpha 剪影，同时保持深色背景透明。
