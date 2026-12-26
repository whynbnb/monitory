import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/native_bridge.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class PrivilegePage extends ConsumerStatefulWidget {
  const PrivilegePage({super.key});

  @override
  ConsumerState<PrivilegePage> createState() => _PrivilegePageState();
}

class _PrivilegePageState extends ConsumerState<PrivilegePage> {
  String? _adbKey;
  bool _busy = false;

  Future<void> _request(String method) async {
    setState(() => _busy = true);
    final ok = await ref.read(privilegeProvider.notifier).request(method);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已授权' : '未获得授权，请检查所选通道状态')),
    );
  }

  Future<void> _showAdbKey() async {
    _adbKey ??= await NativeBridge.instance.adbPublicKey();
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ADB 授权公钥'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '把下面的公钥保存为 ~/.android/adb_keys（或设备 /data/misc/adb/adb_keys）后，'
                '本应用即可通过 adb 通道获得 shell 权限：',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              SelectableText(
                _adbKey ?? '',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _adbKey ?? ''));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('公钥已复制')),
              );
            },
            child: const Text('复制'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(privilegeProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('权限'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.read(privilegeProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 手机竖屏：单列滚动。
          if (constraints.maxWidth < Breakpoints.expanded) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _statusPanel(st),
                const SizedBox(height: Dim.gapL),
                const SectionHeader('可用通道',
                    subtitle: '应用会自动选择能力最高的可用通道',
                    icon: Icons.lock_open),
                for (final p in st.providers) _providerCard(p),
                if (st.providers.isEmpty)
                  const Panel(child: Text('正在探测通道…')),
                const SizedBox(height: Dim.gapL),
                const SectionHeader('使用说明', icon: Icons.help_outline),
                _helpPanel(),
              ],
            );
          }

          // 横屏平板：左侧当前状态与可用通道，右侧使用说明。
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ContentWidth(
              maxWidth: 1280,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _statusPanel(st),
                  const SizedBox(height: Dim.gapL),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionHeader('可用通道',
                                subtitle: '应用会自动选择能力最高的可用通道',
                                icon: Icons.lock_open),
                            for (final p in st.providers) _providerCard(p),
                            if (st.providers.isEmpty)
                              const Panel(child: Text('正在探测通道…')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionHeader('使用说明',
                                icon: Icons.help_outline),
                            _helpPanel(),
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

  Widget _statusPanel(PrivilegeStatus st) {
    return Panel(
      child: Row(
        children: [
          Icon(
            st.elevated ? Icons.verified_user : Icons.shield_outlined,
            size: 32,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前生效：${st.activeName}',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  st.elevated
                      ? '已获得提权，可查看并管理全部进程'
                      : '当前为普通权限，仅能查看本应用与部分系统信息',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _helpPanel() {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _HelpItem(
            title: 'Shizuku（推荐）',
            body:
                '安装 Shizuku 并按其引导（无线调试或 root）启动服务。回到本页点击“请求授权”，'
                '在弹窗中允许即可获得 shell 权限。',
          ),
          _HelpItem(
            title: 'Dhizuku',
            body:
                '适用于已通过 Dhizuku 将本应用设为 Device Owner / Profile Owner 的设备。'
                '初始化后在本页授权，可获得设备策略级能力。',
          ),
          _HelpItem(
            title: 'ADB',
            body:
                '在开发者选项中开启“无线调试”，或由电脑执行 adb tcpip 5555 并 adb connect。'
                '首次需在弹窗中查看并信任本应用公钥。',
          ),
          _HelpItem(
            title: '普通权限',
            body:
                '不做任何提权也能读取 CPU / 内存 / 存储 / 电池 / 网络 / 传感器等硬件信息，'
                '以及本应用的进程。其它应用进程仅能看到有限字段。',
          ),
        ],
      ),
    );
  }

  Widget _providerCard(ProviderStatus p) {
    final scheme = Theme.of(context).colorScheme;
    final active = p.available;
    final leading = switch (p.method) {
      'shizuku' => Icons.extension,
      'dhizuku' => Icons.admin_panel_settings,
      'adb' => Icons.terminal,
      'root' => Icons.developer_mode,
      _ => Icons.shield,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Dim.gap),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(leading, color: active ? scheme.primary : scheme.outline),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(p.displayName,
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                Pill(
                  active
                      ? '可用'
                      : p.installed
                          ? (p.running ? '待授权' : '未运行')
                          : '未安装',
                  color: active
                      ? scheme.primary
                      : p.installed
                          ? scheme.tertiary
                          : scheme.outline,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(p.detail,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    )),
            const SizedBox(height: 10),
            Row(
              children: [
                if (p.method == 'shizuku' || p.method == 'dhizuku')
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => _request(p.method),
                    child: const Text('请求授权'),
                  ),
                if (p.method == 'adb') ...[
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => _request('adb'),
                    child: const Text('检测连接'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _showAdbKey,
                    child: const Text('查看公钥'),
                  ),
                ],
                if (p.method == 'root' && !p.available)
                  const Text('未检测到 Root', style: TextStyle(fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HelpItem extends StatelessWidget {
  final String title;
  final String body;

  const _HelpItem({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 3),
          Text(body,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  )),
        ],
      ),
    );
  }
}
