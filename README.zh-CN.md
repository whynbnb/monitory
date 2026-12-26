<p align="center">
  <img src="design/play_store_icon_512.png" width="132" alt="Monitory 应用图标" />
</p>

# 析微 · Monitory

> Vibe Coding而成（DeepSeek V4.1 Flash 1214 / OpenCode / HITL）

[English](README.md) | **简体中文**

析微（Monitory）是一款无需 Root 即可使用的 Android 任务管理器与硬件信息查看器。应用将实时进程监控、详细硬件信息与紧凑的状态面板整合在 Material 3 界面中，并针对手机与平板自适应布局。支持自动探测 Root、Dhizuku、Shizuku、ADB 提权通道，无可用通道时自动降级为普通权限。

## 功能

- **进程管理** — 展示 CPU、内存、状态、Nice、OOM 等级等进程信息；支持按 CPU / 内存 / 名称 / PID / 线程排序，三态范围筛选（全部 / 应用 / 系统），搜索与独立的内核线程开关。支持 SIGTERM、SIGKILL 与按包名强制停止，并提供 `/proc/<pid>` 原生详情与缓存的应用图标。
- **硬件信息** — 系统、CPU、内存、存储、电池、网络接口与显示参数，支持一键复制全部硬件信息。
- **监控面板** — CPU 与内存实时曲线（约两分钟历史）、CPU 占用 TOP，以及存储 / 网络 / 电池概览。
- **自动提权** — 自动探测可用提权通道并按优先级选择能力最高的就绪通道，无可用通道时平滑降级为普通权限。
- **自适应界面** — Material 3 明暗主题；进程页头部随滚动折叠；手机使用底部导航，平板切换为侧边导航与双列 / 双窗格布局。

## 权限通道

| 通道 | 使用条件 | 说明 |
|---|---|---|
| Dhizuku | 通过 Dhizuku 成为 Device Owner / Profile Owner | 就绪时优先级最高 |
| Root | 已授权的 `su` | 自动检测 |
| Shizuku | 已安装并运行 Shizuku 服务 | 以 shell（uid 2000）身份执行命令 |
| ADB | `127.0.0.1:5555` 可连接本机 adbd | 使用应用生成的 RSA 密钥，详见文档 |
| 普通权限 | 无需配置 | 读取本机 `/proc`、`/sys` 与公开系统 API |

各通道的配置步骤与实现细节见 [权限模型](docs/zh/privileges.md)。查看与管理其它 UID 的进程需要提权。

## 构建

```bash
# 构建 arm64 release APK（便捷脚本）
./scripts/build_apk.sh release arm64
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`。工具链准备、拆分构建、代码生成、测试与本地代理配置见 [构建](docs/zh/building.md)。

## 文档

| English | 中文 | 内容 |
|---|---|---|
| [Architecture](docs/en/architecture.md) | [架构](docs/zh/architecture.md) | 分层结构、数据流、界面与布局 |
| [Privilege model](docs/en/privileges.md) | [权限模型](docs/zh/privileges.md) | 通道优先级、降级策略与各通道配置 |
| [Building](docs/en/building.md) | [构建](docs/zh/building.md) | 依赖、构建脚本、测试、签名与代理约定 |
| [App icon](docs/en/icons.md) | [应用图标](docs/zh/icons.md) | 图标资源、Android 规范适配与重新生成 |

## 说明

- 普通权限下，受 Android 沙箱限制只能看到本应用及同 UID 的进程信息；其它进程缺少命令行、内存等字段属正常现象。
- 结束其它应用的进程、`am force-stop` 等操作必须依赖提权通道。
- Release 构建当前使用 debug 签名配置；正式分发前请配置自己的发布密钥。
- 仓库内不包含任何代理或镜像配置。本机专属网络设置请放在环境变量或 `~/.gradle/gradle.properties` 中。

## 许可证

析微（Monitory）是自由软件，采用 [GNU General Public License v3.0](LICENSE)（GPL-3.0）开源。完整条款见 [LICENSE](LICENSE)。
