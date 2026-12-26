import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rust/api.dart';
import '../rust/hardware.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'about_page.dart';
import 'theme.dart';
import 'widgets.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  final List<double> _cpuHistory = [];
  final List<double> _memHistory = [];
  int _lastTs = 0;

  int _netLastTs = 0;
  int _rxLast = 0;
  int _txLast = 0;
  double _rxRate = 0;
  double _txRate = 0;

  void _record(ProcessSnapshot snap) {
    final ts = snap.timestampMs.toInt();
    if (ts == _lastTs) return;
    _lastTs = ts;
    _cpuHistory.add(snap.overallCpuPercent);
    _memHistory.add(snap.mem.usedPercent);
    if (_cpuHistory.length > 60) _cpuHistory.removeAt(0);
    if (_memHistory.length > 60) _memHistory.removeAt(0);
  }

  void _recordNet(HardwareSnapshot snap) {
    var rx = 0;
    var tx = 0;
    for (final n in snap.nets) {
      rx += n.rxBytes.toInt();
      tx += n.txBytes.toInt();
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_netLastTs != 0) {
      final dt = (now - _netLastTs) / 1000.0;
      if (dt > 0.2) {
        _rxRate = (rx - _rxLast) / dt;
        _txRate = (tx - _txLast) / dt;
        if (_rxRate < 0) _rxRate = 0;
        if (_txRate < 0) _txRate = 0;
      }
    }
    _netLastTs = now;
    _rxLast = rx;
    _txLast = tx;
  }

  @override
  Widget build(BuildContext context) {
    // 用 listen 收集历史序列，避免在 build 中产生副作用
    ref.listen(processProvider, (_, next) {
      final s = next.snapshot;
      if (s != null) _record(s);
    });
    ref.listen(hardwareProvider, (_, next) {
      final hw = next.snapshot;
      if (hw != null && hw.nets.isNotEmpty) _recordNet(hw);
    });

    final proc = ref.watch(processProvider).snapshot;
    final hwState = ref.watch(hardwareProvider);
    final hw = hwState.snapshot;

    if (proc == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('析微'),
            Text('Monitory · 系统状态',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () {
              ref.read(processProvider.notifier).tick();
              ref.read(hardwareProvider.notifier).tick();
            },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '关于',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AboutPage()),
            ),
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 手机竖屏：单列滚动。
          if (constraints.maxWidth < Breakpoints.expanded) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                const _PrivilegeBanner(),
                const SizedBox(height: Dim.gap),
                _overview(proc, hw),
                const SizedBox(height: Dim.gapL),
                _cpuSection(proc, hw),
                const SizedBox(height: Dim.gapL),
                _realtimeCharts(),
                const SizedBox(height: Dim.gapL),
                _memorySection(proc, hw),
                if (hw != null) ...[
                  const SizedBox(height: Dim.gapL),
                  _storageSection(hw),
                  const SizedBox(height: Dim.gapL),
                  _networkSection(hw),
                  const SizedBox(height: Dim.gapL),
                  _batterySection(hw),
                ],
                const SizedBox(height: Dim.gapL),
                _topProcesses(proc),
              ],
            );
          }

          // 横屏平板：顶部状态条与概览占满整行，下方双列排布。
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _PrivilegeBanner(),
                  const SizedBox(height: Dim.gap),
                  _overview(proc, hw),
                  const SizedBox(height: Dim.gapL),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _cpuSection(proc, hw),
                            const SizedBox(height: Dim.gapL),
                            _realtimeCharts(),
                            const SizedBox(height: Dim.gapL),
                            _memorySection(proc, hw),
                          ],
                        ),
                      ),
                      const SizedBox(width: Dim.gapL),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (hw != null) ...[
                              _storageSection(hw),
                              const SizedBox(height: Dim.gapL),
                              _networkSection(hw),
                              const SizedBox(height: Dim.gapL),
                              _batterySection(hw),
                              const SizedBox(height: Dim.gapL),
                            ],
                            _topProcesses(proc),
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

  Widget _overview(ProcessSnapshot proc, HardwareSnapshot? hw) {
    final temp = hw?.cpu.tempC ?? 0;
    final battery = hw?.battery.capacityPercent ?? 0;
    return Row(
      children: [
        _ringCard(
          title: 'CPU',
          value: proc.overallCpuPercent,
          sub: '${proc.ncpu} 核心',
          color: loadColor(context, proc.overallCpuPercent),
        ),
        const SizedBox(width: Dim.gap),
        _ringCard(
          title: '内存',
          value: proc.mem.usedPercent,
          sub: Fmt.kb(proc.mem.usedKb),
          color: loadColor(context, proc.mem.usedPercent),
        ),
        const SizedBox(width: Dim.gap),
        _ringCard(
          title: '温度',
          value: (temp / 100 * 100).clamp(0, 100),
          display: temp <= 0 ? '—' : '${Fmt.num2(temp)}°',
          sub: temp <= 0 ? '不可读' : 'CPU',
          color: loadColor(context, temp / 100 * 100),
        ),
        const SizedBox(width: Dim.gap),
        _ringCard(
          title: '电量',
          value: battery,
          display: hw?.battery.present == true
              ? '${Fmt.num2(battery, digits: 0)}%'
              : '—',
          sub: hw?.battery.status.isNotEmpty == true ? hw!.battery.status : '—',
          color: battery < 20
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.primary,
        ),
      ],
    );
  }

  Widget _ringCard({
    required String title,
    required double value,
    required String sub,
    required Color color,
    String? display,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ring = SizedBox(
      width: 54,
      height: 54,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: (value / 100).clamp(0, 1).toDouble(),
            strokeWidth: 5,
            backgroundColor: scheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation(color),
          ),
          Text(
            display ?? '${Fmt.num2(value, digits: 0)}%',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
    Widget info({required bool start}) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            start ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Text(title, style: tt.labelMedium),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      );
    }

    return Expanded(
      child: Panel(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 横屏平板上卡片变宽，改为横向排布避免空旷。
            if (constraints.maxWidth >= 170) {
              return Row(
                children: [
                  ring,
                  const SizedBox(width: 10),
                  Expanded(child: info(start: true)),
                ],
              );
            }
            return Column(
              children: [
                ring,
                const SizedBox(height: 8),
                info(start: false),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cpuSection(ProcessSnapshot proc, HardwareSnapshot? hw) {
    final cores = proc.perCorePercent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'CPU 核心',
          subtitle: hw == null
              ? null
              : '${hw.cpu.model.isEmpty ? hw.cpu.abi : hw.cpu.model} · ${hw.cpu.governor}',
          icon: Icons.developer_board,
        ),
        Panel(
          child: Column(
            children: [
              for (var i = 0; i < cores.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 36,
                        child: Text('C$i',
                            style: Theme.of(context).textTheme.bodySmall),
                      ),
                      Expanded(
                        child: MetricBar(
                          value: cores[i],
                          height: 6,
                          color: loadColor(context, cores[i]),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 76,
                        child: Text(
                          hw != null && i < hw.cpu.freqKhz.length
                              ? Fmt.hz(hw.cpu.freqKhz[i].toInt())
                              : '',
                          textAlign: TextAlign.right,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      SizedBox(
                        width: 46,
                        child: Text(
                          '${Fmt.num2(cores[i], digits: 0)}%',
                          textAlign: TextAlign.right,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              if (hw != null) ...[
                const Divider(height: 16),
                InfoRow('负载 (1/5/15)',
                    '${Fmt.num2(hw.cpu.load1, digits: 2)}  ${Fmt.num2(hw.cpu.load5, digits: 2)}  ${Fmt.num2(hw.cpu.load15, digits: 2)}',
                    dense: true),
                InfoRow(
                    '频率范围',
                    '${Fmt.hz(hw.cpu.freqMinKhz)} ~ ${Fmt.hz(hw.cpu.freqMaxKhz)}',
                    dense: true),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _realtimeCharts() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('实时曲线', subtitle: '最近约 2 分钟', icon: Icons.show_chart),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _chartLabel('CPU %', Theme.of(context).colorScheme.primary,
                  _cpuHistory),
              const SizedBox(height: 6),
              SizedBox(
                height: 64,
                child: _Sparkline(
                  values: _cpuHistory,
                  max: 100,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              _chartLabel('内存 %', Theme.of(context).colorScheme.tertiary,
                  _memHistory),
              const SizedBox(height: 6),
              SizedBox(
                height: 64,
                child: _Sparkline(
                  values: _memHistory,
                  max: 100,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chartLabel(String text, Color c, List<double> data) {
    final last = data.isEmpty ? 0.0 : data.last;
    return Row(
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(text, style: Theme.of(context).textTheme.labelMedium),
        const Spacer(),
        Text('${Fmt.num2(last)}%',
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _memorySection(ProcessSnapshot proc, HardwareSnapshot? hw) {
    final m = proc.mem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('内存', icon: Icons.memory),
        Panel(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${Fmt.percent(m.usedPercent)} 已用',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  Text('${Fmt.kb(m.usedKb)} / ${Fmt.kb(m.totalKb)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              MetricBar(value: m.usedPercent, height: 10),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('可用 ${Fmt.kb(m.availableKb)}',
                      style: Theme.of(context).textTheme.bodySmall),
                  Text('缓存 ${Fmt.kb(m.cachedKb)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              if (m.swapTotalKb > 0 || m.zramTotalKb > 0) ...[
                const Divider(height: 20),
                InfoRow('交换分区', Fmt.kb(m.swapTotalKb),
                    valueWidget: Text(
                        '${Fmt.kb(m.swapTotalKb - m.swapFreeKb)} / ${Fmt.kb(m.swapTotalKb)}',
                        textAlign: TextAlign.right),
                    dense: true),
                if (m.zramTotalKb > 0)
                  InfoRow('ZRAM', Fmt.kb(m.zramTotalKb),
                      valueWidget: Text(
                          '${Fmt.kb(m.zramTotalKb - m.zramFreeKb)} / ${Fmt.kb(m.zramTotalKb)}',
                          textAlign: TextAlign.right),
                      dense: true),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _storageSection(HardwareSnapshot hw) {
    final stores = hw.storages.where((s) => s.totalKb > 0).take(4).toList();
    if (stores.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('存储', icon: Icons.storage),
        for (final s in stores)
          Padding(
            padding: const EdgeInsets.only(bottom: Dim.gap),
            child: Panel(
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                          s.isRemovable
                              ? Icons.sd_card
                              : Icons.phone_android,
                          size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.mount == '/data' ? '内部存储' : s.mount,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Pill(s.fsType),
                    ],
                  ),
                  const SizedBox(height: 10),
                  MetricBar(value: s.usedPercent, height: 8),
                  const SizedBox(height: 6),
                  // 横屏双列时列宽较窄，用 Wrap 避免长文本溢出。
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      Text('已用 ${Fmt.kb(s.usedKb)}',
                          style: Theme.of(context).textTheme.bodySmall),
                      Text('可用 ${Fmt.kb(s.availKb)}  /  ${Fmt.kb(s.totalKb)}',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _networkSection(HardwareSnapshot hw) {
    if (hw.nets.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('网络', subtitle: '本机接口', icon: Icons.wifi),
        Panel(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _netStat('下载', '${Fmt.bytes(_rxRate)}/s',
                        Icons.south_west, Theme.of(context).colorScheme.primary),
                  ),
                  Expanded(
                    child: _netStat('上传', '${Fmt.bytes(_txRate)}/s',
                        Icons.north_east, Theme.of(context).colorScheme.tertiary),
                  ),
                ],
              ),
              const Divider(height: 20),
              for (final n in hw.nets)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        n.name.startsWith('wlan')
                            ? Icons.wifi
                            : n.name.startsWith('rmnet')
                                ? Icons.signal_cellular_alt
                                : Icons.settings_ethernet,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n.name,
                                style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              [
                                if (n.ipv4.isNotEmpty) n.ipv4,
                                if (n.mac.isNotEmpty && n.mac != '02:00:00:00:00:00')
                                  n.mac,
                              ].join('  ·  '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${n.operstate}\n${Fmt.bytes(n.rxBytes + n.txBytes)}',
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _netStat(String label, String value, IconData icon, Color color) {
    return Column(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(value,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _batterySection(HardwareSnapshot hw) {
    final b = hw.battery;
    if (!b.present) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('电池', icon: Icons.battery_full),
        Panel(
          child: Column(
            children: [
              InfoRow('状态', b.status.isEmpty ? '—' : b.status, dense: true),
              InfoRow('健康', b.health.isEmpty ? '—' : b.health, dense: true),
              InfoRow('温度', b.temperatureC <= 0 ? '—' : '${Fmt.num2(b.temperatureC)} °C', dense: true),
              InfoRow('电压', b.voltageMv == 0 ? '—' : '${b.voltageMv} mV', dense: true),
              InfoRow('电流', b.currentNowMa == 0 ? '—' : '${b.currentNowMa} mA', dense: true),
              InfoRow('技术', b.technology.isEmpty ? '—' : b.technology, dense: true),
              if (b.chargeFullDesignUah > 0)
                InfoRow(
                    '容量',
                    '${((b.chargeFullUah / b.chargeFullDesignUah) * 100).toStringAsFixed(0)}%',
                    valueWidget: Text(
                        '${Fmt.num2(b.chargeFullUah / 1000)} / ${Fmt.num2(b.chargeFullDesignUah / 1000)} mAh',
                        textAlign: TextAlign.right),
                    dense: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topProcesses(ProcessSnapshot proc) {
    final list = [...proc.processes]
      ..sort((a, b) => b.cpuPercent.compareTo(a.cpuPercent));
    final top = list.take(6).where((p) => p.cpuPercent > 0).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('CPU 占用 TOP', icon: Icons.leaderboard),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              for (final p in top)
                ListTile(
                  dense: true,
                  leading: Text(
                    '${p.pid}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  title: Text(shortName(p.name),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text('${Fmt.num2(p.cpuPercent)}%',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: loadColor(context, p.cpuPercent))),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 顶部权限状态条。
class _PrivilegeBanner extends ConsumerWidget {
  const _PrivilegeBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(privilegeProvider);
    final scheme = Theme.of(context).colorScheme;
    final color = st.elevated ? scheme.primary : scheme.tertiary;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(st.elevated ? Icons.verified_user : Icons.shield_outlined,
              color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前权限：${st.activeName}',
                    style: Theme.of(context).textTheme.titleSmall),
                Text(
                  st.elevated
                      ? '可查看并管理全部进程'
                      : '仅可查看部分信息，建议启用 Shizuku / Dhizuku / adb',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => ref.read(privilegeProvider.notifier).refresh(),
            child: const Text('刷新'),
          ),
        ],
      ),
    );
  }
}

/// 简易折线图。
class _Sparkline extends StatelessWidget {
  final List<double> values;
  final double max;
  final Color color;

  const _Sparkline({required this.values, required this.max, required this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SparklinePainter(
        values: values,
        max: max,
        color: color,
        grid: Theme.of(context).colorScheme.outlineVariant,
      ),
      size: Size.infinite,
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final double max;
  final Color color;
  final Color grid;

  _SparklinePainter({
    required this.values,
    required this.max,
    required this.color,
    required this.grid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (values.length < 2) return;

    final path = Path();
    final fill = Path();
    final n = values.length;
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final v = (values[i] / max).clamp(0.0, 1.0);
      final y = size.height * (1 - v);
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(size.width, size.height);
    fill.close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final lastX = size.width;
    final lastY = size.height * (1 - (values.last / max).clamp(0.0, 1.0));
    canvas.drawCircle(Offset(lastX, lastY), 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => true;
}
