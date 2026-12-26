import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_state.dart';
import 'ui/dashboard_page.dart';
import 'ui/hardware_page.dart';
import 'ui/privilege_page.dart';
import 'ui/process_page.dart';
import 'ui/widgets.dart';

class RootShell extends ConsumerStatefulWidget {
  const RootShell({super.key});

  @override
  ConsumerState<RootShell> createState() => _RootShellState();
}

class _RootShellState extends ConsumerState<RootShell>
    with WidgetsBindingObserver {
  int _index = 0;

  static const _pages = [
    DashboardPage(),
    ProcessPage(),
    HardwarePage(),
    PrivilegePage(),
  ];

  static const _items = [
    (
      label: '总览',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
    ),
    (label: '进程', icon: Icons.memory_outlined, selectedIcon: Icons.memory),
    (
      label: '硬件',
      icon: Icons.phone_android_outlined,
      selectedIcon: Icons.phone_android,
    ),
    (label: '权限', icon: Icons.shield_outlined, selectedIcon: Icons.shield),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 进入后台时暂停进程采样，回到前台恢复。
    final active = state == AppLifecycleState.resumed;
    ref.read(processProvider.notifier).setActive(active);
  }

  void _select(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 手机竖屏：底部导航栏。
        if (constraints.maxWidth < Breakpoints.medium) {
          return Scaffold(
            body: IndexedStack(index: _index, children: _pages),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: [
                for (final it in _items)
                  NavigationDestination(
                    icon: Icon(it.icon),
                    selectedIcon: Icon(it.selectedIcon),
                    label: it.label,
                  ),
              ],
            ),
          );
        }

        // 横屏平板 / 宽屏：左侧导航栏，内容区占满剩余空间。
        final extended = constraints.maxWidth >= Breakpoints.large;
        final roomy = constraints.maxHeight >= 560;
        return Scaffold(
          body: SafeArea(
            top: false,
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  extended: extended,
                  labelType: extended
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  leading: roomy ? _RailBrand(extended: extended) : null,
                  destinations: [
                    for (final it in _items)
                      NavigationRailDestination(
                        icon: Icon(it.icon),
                        selectedIcon: Icon(it.selectedIcon),
                        label: Text(it.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: IndexedStack(index: _index, children: _pages),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 侧边导航顶部的品牌标识（高度不足的横屏手机上省略）。
class _RailBrand extends StatelessWidget {
  final bool extended;

  const _RailBrand({required this.extended});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badge = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.monitor_heart_outlined,
        color: scheme.onPrimaryContainer,
        size: 22,
      ),
    );
    if (!extended) {
      return SizedBox(
        width: 72,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: badge,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Row(
        children: [
          badge,
          const SizedBox(width: 10),
          Text(
            '析微',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
