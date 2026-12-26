// 布局回归测试：在手机竖屏与横屏平板等多种窗口尺寸下渲染各个页面，
// 确保自适应导航、单/双栏与双窗格布局不出现溢出或异常。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monitory/src/app.dart';
import 'package:monitory/src/core/native_bridge.dart';
import 'package:monitory/src/rust/api.dart';
import 'package:monitory/src/rust/hardware.dart';
import 'package:monitory/src/rust/proc.dart';
import 'package:monitory/src/state/app_state.dart';
import 'package:monitory/src/ui/about_page.dart';
import 'package:monitory/src/ui/theme.dart';
import 'package:monitory/src/ui/widgets.dart';

ProcInfo _proc({
  required int pid,
  required int uid,
  required String name,
  String cmdline = '',
  double cpu = 0,
  int rssKb = 100000,
  int threads = 1,
  bool kernelThread = false,
  bool isSelf = false,
}) {
  return ProcInfo(
    pid: pid,
    ppid: 1,
    uid: uid,
    name: name,
    cmdline: cmdline,
    state: 'S',
    kernelThread: kernelThread,
    rssKb: rssKb,
    vsizeKb: rssKb * 10,
    utime: 100,
    stime: 20,
    threads: threads,
    priority: 20,
    nice: 0,
    pgrp: pid,
    session: pid,
    oomScoreAdj: 0,
    oomLevel: '后台',
    cgroup: '/',
    running: cpu > 5,
    starttime: 10,
    cpuTotal: 120,
    cpuPercent: cpu,
    isSelf: isSelf,
  );
}

MemInfo _mem() => const MemInfo(
  totalKb: 12000000,
  availableKb: 5000000,
  freeKb: 1000000,
  buffersKb: 100000,
  cachedKb: 3000000,
  swapTotalKb: 4000000,
  swapFreeKb: 3000000,
  swapCachedKb: 0,
  zramTotalKb: 2000000,
  zramFreeKb: 1500000,
  usedKb: 7000000,
  usedPercent: 58.3,
);

ProcessSnapshot _procSnap() {
  final procs = [
    _proc(
      pid: 4321,
      uid: 10123,
      name: 'com.example.app',
      cmdline: 'com.example.app',
      cpu: 23.4,
      rssKb: 234567,
      threads: 12,
    ),
    _proc(
      pid: 987,
      uid: 1000,
      name: 'system_server',
      cpu: 5.2,
      rssKb: 812345,
      threads: 80,
    ),
    _proc(pid: 2, uid: 0, name: 'kthreadd', kernelThread: true),
    _proc(
      pid: 1234,
      uid: 10200,
      name: 'me.whynbnb.monitory',
      cmdline: 'me.whynbnb.monitory',
      cpu: 1.0,
      rssKb: 123456,
      threads: 24,
      isSelf: true,
    ),
  ];
  return ProcessSnapshot(
    timestampMs: 1000,
    processes: procs,
    overallCpuPercent: 28.3,
    perCorePercent: Float32List.fromList([10, 20, 30, 40, 50, 60, 70, 80]),
    totalCount: procs.length,
    runningCount: 2,
    ncpu: 8,
    mem: _mem(),
  );
}

HardwareSnapshot _hwSnap() {
  final cpu = CpuInfo(
    model: 'Qualcomm Snapdragon 8 Gen 3',
    hardware: 'qcom',
    coresOnline: 8,
    coresTotal: 8,
    freqKhz: Int64List.fromList([
      1800000,
      1800000,
      2400000,
      2400000,
      3000000,
      3000000,
      3200000,
      3200000,
    ]),
    freqMinKhz: 300000,
    freqMaxKhz: 3200000,
    governor: 'walt',
    abi: 'arm64-v8a',
    tempC: 42.5,
    perCorePercent: Float32List.fromList([10, 20, 30, 40, 50, 60, 70, 80]),
    load1: 2.1,
    load5: 1.8,
    load15: 1.5,
  );
  const mem = MemInfo(
    totalKb: 12000000,
    availableKb: 5000000,
    freeKb: 1000000,
    buffersKb: 100000,
    cachedKb: 3000000,
    swapTotalKb: 4000000,
    swapFreeKb: 3000000,
    swapCachedKb: 0,
    zramTotalKb: 2000000,
    zramFreeKb: 1500000,
    usedKb: 7000000,
    usedPercent: 58.3,
  );
  const storages = [
    StorageInfo(
      mount: '/data',
      fsType: 'f2fs',
      totalKb: 240000000,
      usedKb: 120000000,
      availKb: 120000000,
      usedPercent: 50.0,
      isRemovable: false,
      isEncrypted: true,
    ),
    StorageInfo(
      mount: '/storage/emulated',
      fsType: 'fuse',
      totalKb: 240000000,
      usedKb: 120000000,
      availKb: 120000000,
      usedPercent: 50.0,
      isRemovable: false,
      isEncrypted: false,
    ),
  ];
  const battery = BatteryInfo(
    present: true,
    status: '充电中',
    health: '良好',
    capacityPercent: 76.0,
    temperatureC: 31.2,
    voltageMv: 4300,
    currentNowMa: 1500,
    chargeCounterUah: 3000000,
    technology: 'Li-ion',
    chargeFullUah: 5000000,
    chargeFullDesignUah: 5200000,
  );
  const nets = [
    NetInterface(
      name: 'wlan0',
      mac: 'aa:bb:cc:dd:ee:ff',
      operstate: 'up',
      speedMbps: 866,
      rxBytes: 123456789,
      txBytes: 9876543,
      rxPackets: 123456,
      txPackets: 12345,
      ipv4: '192.168.31.200',
      ipv6: 'fe80::1',
    ),
    NetInterface(
      name: 'rmnet0',
      mac: '02:00:00:00:00:00',
      operstate: 'down',
      speedMbps: 0,
      rxBytes: 0,
      txBytes: 0,
      rxPackets: 0,
      txPackets: 0,
      ipv4: '',
      ipv6: '',
    ),
  ];
  const display = DisplayInfo(
    width: 2560,
    height: 1600,
    density: 2.0,
    refreshRate: 120,
    name: 'Built-in',
  );
  const system = SystemInfo(
    kernel: '5.15.104-android14',
    androidVersion: '14',
    sdk: 34,
    buildId: 'AP2A.240805.005',
    fingerprint:
        'google/husky/husky:14/AP2A.240805.005/12025142:user/release-keys',
    board: 'kalama',
    brand: 'google',
    device: 'husky',
    manufacturer: 'Google',
    model: 'Pixel 8 Pro',
    product: 'husky',
    soc: 'Tensor G3',
    abi: 'arm64-v8a',
    abiList: ['arm64-v8a', 'armeabi-v7a', 'armeabi'],
    selinux: 'Enforcing',
    uptimeSec: 123456,
    isRooted: false,
    bootloader: 'ripcurrent-14.4-11403078',
  );
  return HardwareSnapshot(
    cpu: cpu,
    mem: mem,
    storages: storages,
    battery: battery,
    nets: nets,
    display: display,
    system: system,
  );
}

const _display = DisplayMetricsInfo(
  width: 2560,
  height: 1600,
  density: 2.0,
  refreshRate: 120,
  name: 'Built-in',
);

PrivilegeStatus _privilege() => const PrivilegeStatus(
  providers: [
    ProviderStatus(
      method: 'root',
      level: 4,
      installed: false,
      running: false,
      granted: false,
      available: false,
      detail: '未检测到 su',
    ),
    ProviderStatus(
      method: 'dhizuku',
      level: 3,
      installed: false,
      running: false,
      granted: false,
      available: false,
      detail: '未安装 Dhizuku',
    ),
    ProviderStatus(
      method: 'shizuku',
      level: 2,
      installed: true,
      running: true,
      granted: true,
      available: true,
      detail: 'uid=2000(shell)',
    ),
    ProviderStatus(
      method: 'adb',
      level: 1,
      installed: true,
      running: false,
      granted: false,
      available: false,
      detail: '未连接',
    ),
  ],
  activeMethod: 'shizuku',
  activeLevel: 2,
  elevated: true,
);

class _FakeProcessMonitor extends ProcessMonitor {
  @override
  ProcessState build() => ProcessState(snapshot: _procSnap());

  @override
  Future<void> tick() async {}

  @override
  void setActive(bool active) {}
}

class _FakeHardwareMonitor extends HardwareMonitor {
  @override
  HardwareState build() =>
      HardwareState(snapshot: _hwSnap(), display: _display);

  @override
  Future<void> tick() async {}
}

class _FakePrivilegeController extends PrivilegeController {
  @override
  PrivilegeStatus build() => _privilege();

  @override
  Future<void> refresh() async {}

  @override
  Future<bool> request(String method) async => false;
}

Widget _app() {
  return ProviderScope(
    overrides: [
      processProvider.overrideWith(_FakeProcessMonitor.new),
      hardwareProvider.overrideWith(_FakeHardwareMonitor.new),
      privilegeProvider.overrideWith(_FakePrivilegeController.new),
      appCatalogProvider.overrideWith(
        (ref) async => AppCatalog.from([
          AppInfo.fromJson({
            'packageName': 'com.example.app',
            'uid': 10123,
            'label': '示例应用',
            'system': false,
            'versionName': '1.0',
            'enabled': true,
          }),
        ]),
      ),
    ],
    child: MaterialApp(
      theme: buildMonitoryTheme(Brightness.light, null),
      home: const RootShell(),
    ),
  );
}

Future<void> _pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app());
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openTab(WidgetTester tester, String label) async {
  // 底部导航与侧边导航中都有同名标签，取可见的第一个。
  final finder = find.text(label).last;
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('手机竖屏 412x915：底部导航 + 单列布局', (tester) async {
    await _pumpAt(tester, const Size(412, 915));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.takeException(), isNull);

    await _openTab(tester, '进程');
    expect(find.text('搜索名称 / PID / UID / 应用'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _openTab(tester, '硬件');
    expect(find.text('系统'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _openTab(tester, '权限');
    expect(find.text('可用通道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏平板 1280x800：侧边导航(展开) + 双列/双窗格', (tester) async {
    await _pumpAt(tester, const Size(1280, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);

    // 总览：双列后左右两列的关键区块同时可见。
    expect(find.text('CPU 核心'), findsOneWidget);
    expect(find.text('实时曲线'), findsOneWidget);
    expect(find.text('存储'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 进程：双窗格，未选中时右侧显示占位提示。
    await _openTab(tester, '进程');
    expect(find.text('选择进程查看详情'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 选中一个进程后右侧显示详情。
    await tester.tap(find.text('示例应用'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('选择进程查看详情'), findsNothing);
    expect(find.text('原生详情'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _openTab(tester, '硬件');
    expect(find.text('系统'), findsOneWidget);
    expect(find.text('网络接口'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _openTab(tester, '权限');
    expect(find.text('可用通道'), findsOneWidget);
    expect(find.text('使用说明'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏小尺寸 960x600 与 1024x768 不溢出', (tester) async {
    for (final size in const [Size(960, 600), Size(1024, 768)]) {
      await _pumpAt(tester, size);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final tab in const ['进程', '硬件', '权限', '总览']) {
        await _openTab(tester, tab);
        expect(tester.takeException(), isNull, reason: '$size $tab');
      }
    }
  });

  testWidgets('横屏手机 915x412：侧边导航不溢出', (tester) async {
    await _pumpAt(tester, const Size(915, 412));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final tab in const ['进程', '硬件', '权限', '总览']) {
      await _openTab(tester, tab);
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('关于页面：手机与横屏平板均展示完整信息且不溢出', (tester) async {
    for (final size in const [Size(412, 915), Size(1280, 800)]) {
      await _pumpAt(tester, size);
      await tester.tap(find.byTooltip('关于'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('关于'), findsOneWidget);
      expect(find.text(kUpstreamUrl), findsWidgets);
      expect(find.textContaining('GPL-3.0'), findsWidgets);
      expect(tester.takeException(), isNull, reason: '$size about');

      // 完整许可证可正常读取并展示。
      final licenseBtn = find.text('查看完整许可证');
      if (size.width < 840) {
        await tester.dragUntilVisible(
          licenseBtn,
          find.descendant(
            of: find.byType(AboutPage),
            matching: find.byType(ListView),
          ),
          const Offset(0, -300),
        );
      }
      await tester.ensureVisible(licenseBtn);
      await tester.pump();
      await tester.tap(licenseBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('GNU GENERAL PUBLIC LICENSE'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size license');

      // 重置整棵树，避免下一轮复用当前路由与弹窗。
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('折叠屏/小平板 700x800：侧边导航 + 单列内容', (tester) async {
    await _pumpAt(tester, const Size(700, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(ContentWidth), findsNothing);
    expect(tester.takeException(), isNull);
    await _openTab(tester, '进程');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('示例应用'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
