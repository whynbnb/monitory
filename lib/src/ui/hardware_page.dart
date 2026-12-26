import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/native_bridge.dart';
import '../rust/hardware.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'theme.dart';
import 'widgets.dart';

class HardwarePage extends ConsumerWidget {
  const HardwarePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(hardwareProvider);
    final hw = state.snapshot;
    if (hw == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('硬件'),
        actions: [
          IconButton(
            tooltip: '复制全部',
            onPressed: () => _copyAll(context, hw, state.display),
            icon: const Icon(Icons.copy_all),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.read(hardwareProvider.notifier).tick(),
            icon: const Icon(Icons.refresh),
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
                _deviceCard(context, hw, state.display),
                const SizedBox(height: Dim.gapL),
                _systemSection(context, hw.system),
                const SizedBox(height: Dim.gapL),
                _cpuSection(context, hw.cpu),
                const SizedBox(height: Dim.gapL),
                _memorySection(context, hw.mem),
                const SizedBox(height: Dim.gapL),
                _storageSection(context, hw.storages),
                const SizedBox(height: Dim.gapL),
                _batterySection(context, hw.battery),
                const SizedBox(height: Dim.gapL),
                _networkSection(context, hw.nets),
                if (state.display != null) ...[
                  const SizedBox(height: Dim.gapL),
                  _displaySection(context, state.display!),
                ],
              ],
            );
          }

          // 横屏平板：设备卡片占满整行，下方信息分两列。
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _deviceCard(context, hw, state.display),
                  const SizedBox(height: Dim.gapL),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _systemSection(context, hw.system),
                            const SizedBox(height: Dim.gapL),
                            _cpuSection(context, hw.cpu),
                            if (state.display != null) ...[
                              const SizedBox(height: Dim.gapL),
                              _displaySection(context, state.display!),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: Dim.gapL),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _memorySection(context, hw.mem),
                            const SizedBox(height: Dim.gapL),
                            _storageSection(context, hw.storages),
                            const SizedBox(height: Dim.gapL),
                            _batterySection(context, hw.battery),
                            const SizedBox(height: Dim.gapL),
                            _networkSection(context, hw.nets),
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

  Widget _deviceCard(BuildContext context, HardwareSnapshot hw, DisplayMetricsInfo? d) {
    final s = hw.system;
    return Panel(
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.phone_android,
                color: Theme.of(context).colorScheme.onPrimaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [s.manufacturer, s.model]
                      .where((e) => e.isNotEmpty)
                      .join(' ')
                      .trim()
                      .isEmpty
                      ? '未知设备'
                      : '${s.manufacturer} ${s.model}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Android ${s.androidVersion}  ·  SDK ${s.sdk}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(s.abi.toUpperCase(), icon: Icons.memory),
                    if (s.soc.isNotEmpty) Pill(s.soc),
                    if (s.isRooted)
                      Pill('已 Root',
                          color: Theme.of(context).colorScheme.error),
                    Pill(s.selinux),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _systemSection(BuildContext context, SystemInfo s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('系统', icon: Icons.info_outline),
        Panel(
          child: Column(
            children: [
              InfoRow('品牌', s.brand, dense: true),
              InfoRow('型号', s.model, dense: true),
              InfoRow('设备代号', s.device, dense: true),
              InfoRow('产品', s.product, dense: true),
              InfoRow('主板', s.board, dense: true),
              InfoRow('SoC', s.soc.isEmpty ? '—' : s.soc, dense: true),
              InfoRow('Android', s.androidVersion, dense: true),
              InfoRow('SDK', '${s.sdk}', dense: true),
              InfoRow('内核', s.kernel, dense: true),
              InfoRow('Build ID', s.buildId, dense: true),
              InfoRow('Bootloader', s.bootloader.isEmpty ? '—' : s.bootloader, dense: true),
              InfoRow('SELinux', s.selinux, dense: true),
              InfoRow('ABI', s.abiList.isEmpty ? s.abi : s.abiList.join(', '), dense: true),
              InfoRow('开机时长', Fmt.uptime(s.uptimeSec), dense: true),
              InfoRow('指纹', s.fingerprint, dense: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cpuSection(BuildContext context, CpuInfo c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('处理器', icon: Icons.developer_board),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoRow('型号', c.model.isEmpty ? c.hardware : c.model, dense: true),
              if (c.hardware.isNotEmpty)
                InfoRow('硬件平台', c.hardware, dense: true),
              InfoRow('架构', c.abi, dense: true),
              InfoRow('核心数', '${c.coresOnline} / ${c.coresTotal}', dense: true),
              InfoRow('调频器', c.governor.isEmpty ? '—' : c.governor, dense: true),
              InfoRow('频率范围',
                  '${Fmt.hz(c.freqMinKhz)} ~ ${Fmt.hz(c.freqMaxKhz)}',
                  dense: true),
              InfoRow('当前温度',
                  c.tempC <= 0 ? '—' : '${Fmt.num2(c.tempC)} °C',
                  dense: true),
              InfoRow('负载',
                  '${Fmt.num2(c.load1, digits: 2)} / ${Fmt.num2(c.load5, digits: 2)} / ${Fmt.num2(c.load15, digits: 2)}',
                  dense: true),
              if (c.freqKhz.isNotEmpty) ...[
                const Divider(height: 20),
                Text('各核心当前频率',
                    style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < c.freqKhz.length; i++)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            Text('C$i',
                                style: Theme.of(context).textTheme.bodySmall),
                            Text(Fmt.hz(c.freqKhz[i].toInt()),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _memorySection(BuildContext context, MemInfo m) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('内存', icon: Icons.memory),
        Panel(
          child: Column(
            children: [
              InfoRow('总量', Fmt.kb(m.totalKb), dense: true),
              InfoRow('已用', '${Fmt.kb(m.usedKb)} (${Fmt.percent(m.usedPercent)})', dense: true),
              InfoRow('可用', Fmt.kb(m.availableKb), dense: true),
              InfoRow('空闲', Fmt.kb(m.freeKb), dense: true),
              InfoRow('缓存', Fmt.kb(m.cachedKb), dense: true),
              InfoRow('缓冲', Fmt.kb(m.buffersKb), dense: true),
              InfoRow('交换总量', Fmt.kb(m.swapTotalKb), dense: true),
              InfoRow('交换可用', Fmt.kb(m.swapFreeKb), dense: true),
              if (m.zramTotalKb > 0)
                InfoRow('ZRAM', Fmt.kb(m.zramTotalKb), dense: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _storageSection(BuildContext context, List<StorageInfo> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('存储', icon: Icons.storage),
        for (final s in list)
          Padding(
            padding: const EdgeInsets.only(bottom: Dim.gap),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(s.isRemovable ? Icons.sd_card : Icons.phone_android,
                          size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.mount == '/data'
                              ? '内部存储 (/data)'
                              : s.mount,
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
                      Text('可用 ${Fmt.kb(s.availKb)}',
                          style: Theme.of(context).textTheme.bodySmall),
                      Text('共 ${Fmt.kb(s.totalKb)}',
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

  Widget _batterySection(BuildContext context, BatteryInfo b) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('电池', icon: Icons.battery_charging_full),
        Panel(
          child: Column(
            children: [
              InfoRow('是否在位', b.present ? '是' : '否', dense: true),
              InfoRow('状态', b.status.isEmpty ? '—' : b.status, dense: true),
              InfoRow('健康', b.health.isEmpty ? '—' : b.health, dense: true),
              InfoRow('电量', '${Fmt.num2(b.capacityPercent, digits: 0)}%', dense: true),
              InfoRow('温度', b.temperatureC <= 0 ? '—' : '${Fmt.num2(b.temperatureC)} °C', dense: true),
              InfoRow('电压', b.voltageMv == 0 ? '—' : '${b.voltageMv} mV', dense: true),
              InfoRow('电流', b.currentNowMa == 0 ? '—' : '${b.currentNowMa} mA', dense: true),
              InfoRow('技术', b.technology.isEmpty ? '—' : b.technology, dense: true),
              InfoRow('满电容量',
                  b.chargeFullUah > 0 ? '${Fmt.num2(b.chargeFullUah / 1000)} mAh' : '—',
                  dense: true),
              InfoRow('设计容量',
                  b.chargeFullDesignUah > 0
                      ? '${Fmt.num2(b.chargeFullDesignUah / 1000)} mAh'
                      : '—',
                  dense: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _networkSection(BuildContext context, List<NetInterface> list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('网络接口', icon: Icons.wifi),
        for (final n in list)
          Padding(
            padding: const EdgeInsets.only(bottom: Dim.gap),
            child: Panel(
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        n.name.startsWith('wlan')
                            ? Icons.wifi
                            : n.name.startsWith('rmnet')
                                ? Icons.signal_cellular_alt
                                : Icons.settings_ethernet,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(n.name,
                            style: Theme.of(context).textTheme.titleSmall),
                      ),
                      Pill(n.operstate.isEmpty ? 'unknown' : n.operstate),
                    ],
                  ),
                  const SizedBox(height: 8),
                  InfoRow('IPv4', n.ipv4.isEmpty ? '—' : n.ipv4, dense: true),
                  InfoRow('IPv6', n.ipv6.isEmpty ? '—' : n.ipv6, dense: true),
                  InfoRow('MAC', n.mac.isEmpty ? '—' : n.mac, dense: true),
                  if (n.speedMbps > 0)
                    InfoRow('速率', '${n.speedMbps} Mbps', dense: true),
                  InfoRow(
                      '流量',
                      '收 ${Fmt.bytes(n.rxBytes)}  ·  发 ${Fmt.bytes(n.txBytes)}',
                      dense: true),
                  InfoRow('包数',
                      '收 ${n.rxPackets}  ·  发 ${n.txPackets}',
                      dense: true),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _displaySection(BuildContext context, DisplayMetricsInfo d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('显示', icon: Icons.aspect_ratio),
        Panel(
          child: Column(
            children: [
              InfoRow('分辨率', '${d.width} × ${d.height}', dense: true),
              InfoRow('密度', '${d.density.toStringAsFixed(2)} (${(d.density * 160).round()} dpi)', dense: true),
              InfoRow('刷新率', '${d.refreshRate.toStringAsFixed(1)} Hz', dense: true),
            ],
          ),
        ),
      ],
    );
  }

  void _copyAll(BuildContext context, HardwareSnapshot hw, DisplayMetricsInfo? d) {
    final sync = StringBuffer();
    final s = hw.system;
    sync.writeln('=== 析微 Monitory · 硬件信息 ===');
    sync.writeln('[系统]');
    sync.writeln('品牌/型号: ${s.brand} ${s.model}');
    sync.writeln('设备/产品: ${s.device} / ${s.product}');
    sync.writeln('主板: ${s.board}  SoC: ${s.soc}');
    sync.writeln('Android: ${s.androidVersion} (SDK ${s.sdk})');
    sync.writeln('内核: ${s.kernel}');
    sync.writeln('Build: ${s.buildId}');
    sync.writeln('ABI: ${s.abiList.join(", ")}');
    sync.writeln('SELinux: ${s.selinux}  Rooted: ${s.isRooted}');
    sync.writeln('开机: ${Fmt.uptime(s.uptimeSec)}');
    sync.writeln('[CPU]');
    sync.writeln('${hw.cpu.model} | ${hw.cpu.coresOnline} 核 | ${Fmt.hz(hw.cpu.freqMinKhz)}~${Fmt.hz(hw.cpu.freqMaxKhz)}');
    sync.writeln('温度: ${hw.cpu.tempC}°C  负载: ${hw.cpu.load1}/${hw.cpu.load5}/${hw.cpu.load15}');
    sync.writeln('[内存]');
    sync.writeln('总 ${Fmt.kb(hw.mem.totalKb)} / 用 ${Fmt.kb(hw.mem.usedKb)} / 可用 ${Fmt.kb(hw.mem.availableKb)}');
    sync.writeln('[存储]');
    for (final st in hw.storages) {
      sync.writeln('${st.mount}: ${Fmt.kb(st.usedKb)}/${Fmt.kb(st.totalKb)} (${Fmt.percent(st.usedPercent)})');
    }
    sync.writeln('[电池]');
    sync.writeln('${hw.battery.capacityPercent}% ${hw.battery.status} ${hw.battery.temperatureC}°C');
    if (d != null) sync.writeln('[显示] ${d.width}x${d.height} ${d.refreshRate}Hz');
    Clipboard.setData(ClipboardData(text: sync.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('硬件信息已复制')),
    );
  }
}
