import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/native_bridge.dart';
import '../state/icon_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// 项目上游地址。
const kUpstreamUrl = 'https://github.com/whynbnb/monitory';

/// 应用包名（用于读取自身图标）。
const kAppPackageName = 'me.whynbnb.monitory';

/// 完整的「关于」页面：应用信息、上游地址、开源协议与致谢。
class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  AppBuildInfo? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final info = await NativeBridge.instance.appInfo();
    if (mounted) setState(() => _info = info);
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _openUpstream() async {
    final ok = await NativeBridge.instance.openUrl(kUpstreamUrl);
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('无法打开浏览器，请复制上游地址后手动访问')),
    );
  }

  void _showLicense() {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final h = (MediaQuery.sizeOf(ctx).height * 0.55).clamp(180.0, 460.0);
        return AlertDialog(
          title: const Text('GNU General Public License v3.0'),
          content: SizedBox(
            height: h,
            child: FutureBuilder<String>(
              future: rootBundle.loadString('LICENSE'),
              builder: (ctx, snap) {
                if (snap.hasError) {
                  return Text('读取许可证失败：${snap.error}');
                }
                final text = snap.data;
                if (text == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.45,
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  String get _versionLabel {
    final info = _info;
    if (info == null) return '读取中…';
    if (info.versionName.isEmpty) return '${info.versionCode}';
    return info.versionCode > 0
        ? '${info.versionName} (${info.versionCode})'
        : info.versionName;
  }

  String get _packageName {
    final info = _info;
    return info != null && info.packageName.isNotEmpty
        ? info.packageName
        : kAppPackageName;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 手机竖屏：单列滚动。
          if (constraints.maxWidth < Breakpoints.expanded) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                _hero(context),
                const SizedBox(height: Dim.gapL),
                _introSection(context),
                const SizedBox(height: Dim.gapL),
                _infoSection(context),
                const SizedBox(height: Dim.gapL),
                _upstreamSection(context),
                const SizedBox(height: Dim.gapL),
                _licenseSection(context),
                const SizedBox(height: Dim.gapL),
                _creditsSection(context),
              ],
            );
          }

          // 横屏平板：左列应用简介与致谢，右列信息、上游地址与许可证。
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ContentWidth(
              maxWidth: 1080,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _hero(context),
                  const SizedBox(height: Dim.gapL),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _introSection(context),
                            const SizedBox(height: Dim.gapL),
                            _creditsSection(context),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _infoSection(context),
                            const SizedBox(height: Dim.gapL),
                            _upstreamSection(context),
                            const SizedBox(height: Dim.gapL),
                            _licenseSection(context),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _hero(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Panel(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          _AppIcon(packageName: _packageName),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '析微',
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'Monitory',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Pill('版本 $_versionLabel', icon: Icons.tag),
                    Pill('GPL-3.0', color: scheme.tertiary,
                        icon: Icons.balance),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _introSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('应用简介', icon: Icons.description_outlined),
        Panel(
          child: Text(
            '析微（Monitory）是一款无需 Root 即可使用的 Android 任务管理器与硬件信息查看器。'
            '应用提供进程管理、硬件信息、实时监控面板，并可自动探测 Root、Dhizuku、Shizuku、'
            'ADB 提权通道；无可用通道时自动降级为普通权限。',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _infoSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('应用信息', icon: Icons.info_outline),
        Panel(
          child: Column(
            children: [
              const InfoRow('应用名称', '析微 · Monitory'),
              const Divider(),
              InfoRow('包名', _packageName),
              const Divider(),
              InfoRow('版本', _versionLabel),
              const Divider(),
              const InfoRow('开源协议', 'GNU GPL v3.0'),
              const Divider(),
              const InfoRow('技术栈', 'Flutter · Rust · Kotlin'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _upstreamSection(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('上游地址', icon: Icons.link),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                kUpstreamUrl,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'GitHub · whynbnb/monitory',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _openUpstream,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('打开项目主页'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _copy(kUpstreamUrl, '上游地址已复制'),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('复制地址'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _licenseSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('开源许可', icon: Icons.balance),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'GNU General Public License v3.0',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Text(
                '本应用是自由软件，遵循 GPL-3.0 许可协议发布，可自由使用、研究、修改与分发。',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _showLicense,
                icon: const Icon(Icons.article_outlined, size: 18),
                label: const Text('查看完整许可证'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _creditsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('致谢', icon: Icons.favorite_outline),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              _CreditLine(
                title: '开发方式',
                body: 'Vibe Coding而成（DeepSeek V4.1 Flash 1214 / OpenCode / HITL）',
              ),
              _CreditLine(
                title: '开源组件',
                body:
                    'Flutter、Dart、Rust、Kotlin、flutter_rust_bridge、Riverpod、'
                    'Shizuku API、Dhizuku-API',
              ),
              _CreditLine(
                title: '上游仓库',
                body: kUpstreamUrl,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CreditLine extends StatelessWidget {
  final String title;
  final String body;

  const _CreditLine({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 3),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 应用自身图标：优先使用系统返回的图标，失败时显示兜底图形。
class _AppIcon extends StatelessWidget {
  final String packageName;

  const _AppIcon({required this.packageName});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 78,
      height: 78,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Icon(
        Icons.monitor_heart_outlined,
        size: 40,
        color: scheme.onPrimaryContainer,
      ),
    );

    Widget content = fallback;
    final cached = IconRepository.instance.imageFor(packageName);
    if (cached != null) {
      content = _image(cached);
    } else {
      content = FutureBuilder<ui.Image?>(
        future: IconRepository.instance.load(packageName),
        builder: (ctx, snap) {
          final img = snap.data;
          return img == null ? fallback : _image(img);
        },
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(width: 78, height: 78, child: content),
    );
  }

  Widget _image(ui.Image image) => RawImage(
        image: image,
        width: 78,
        height: 78,
        fit: BoxFit.cover,
      );
}
