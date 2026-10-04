import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/native_bridge.dart';
import '../rust/api.dart';
import '../rust/hardware.dart';
import '../rust/proc.dart';

/// 采样周期。
const kUiFastMs = 2000;

/// 进程采样状态。
class ProcessState {
  final ProcessSnapshot? snapshot;
  final bool loading;
  final String? error;

  const ProcessState({this.snapshot, this.loading = false, this.error});

  ProcessState copyWith({
    ProcessSnapshot? snapshot,
    bool? loading,
    String? error,
  }) =>
      ProcessState(
        snapshot: snapshot ?? this.snapshot,
        loading: loading ?? this.loading,
        error: error,
      );
}

/// 硬件快照状态。
class HardwareState {
  final HardwareSnapshot? snapshot;
  final DisplayMetricsInfo? display;
  final bool loading;
  final String? error;

  const HardwareState({
    this.snapshot,
    this.display,
    this.loading = false,
    this.error,
  });
}

/// 权限探测状态（初始为普通权限，避免异步前的空窗）。
final privilegeProvider =
    NotifierProvider<PrivilegeController, PrivilegeStatus>(
        PrivilegeController.new);

class PrivilegeController extends Notifier<PrivilegeStatus> {
  bool _refreshing = false;

  @override
  PrivilegeStatus build() {
    Future.microtask(refresh);
    return PrivilegeStatus.normal();
  }

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      state = await NativeBridge.instance.status();
    } finally {
      _refreshing = false;
    }
  }

  Future<bool> request(String method) async {
    final ok = switch (method) {
      'shizuku' => await NativeBridge.instance.requestShizukuPermission(),
      'dhizuku' => await NativeBridge.instance.requestDhizukuPermission(),
      _ => false,
    };
    await refresh();
    return ok;
  }
}

/// 进程监控。
final processProvider =
    NotifierProvider<ProcessMonitor, ProcessState>(ProcessMonitor.new);

class ProcessMonitor extends Notifier<ProcessState> {
  Timer? _timer;
  bool _busy = false;
  bool _active = true;

  @override
  ProcessState build() {
    ref.onDispose(() => _timer?.cancel());
    _schedule();
    Future.microtask(tick);
    return const ProcessState(loading: true);
  }

  void _schedule() {
    _timer?.cancel();
    if (!_active) return;
    _timer = Timer.periodic(const Duration(milliseconds: kUiFastMs), (_) => tick());
  }

  /// 前后台切换：后台时暂停采样以省电。
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    _schedule();
  }

  Future<void> tick() async {
    if (_busy || !_active) return;
    _busy = true;
    try {
      List<ProcInfo>? elevated;
      if (ref.read(privilegeProvider).elevated) {
        final text = await NativeBridge.instance.processTable();
        if (text != null && text.trim().isNotEmpty) {
          elevated = await parseProcessTable(text: text);
        }
      }
      final snap = await scanProcesses(elevated: elevated);
      state = ProcessState(snapshot: snap);
    } catch (e) {
      state = state.copyWith(error: '$e');
    } finally {
      _busy = false;
    }
  }
}

/// 硬件信息监控。
final hardwareProvider =
    NotifierProvider<HardwareMonitor, HardwareState>(HardwareMonitor.new);

class HardwareMonitor extends Notifier<HardwareState> {
  Timer? _timer;
  bool _busy = false;

  @override
  HardwareState build() {
    ref.onDispose(() => _timer?.cancel());
    _timer = Timer.periodic(
        const Duration(seconds: 2), (_) => tick());
    Future.microtask(() async {
      final disp = await NativeBridge.instance.display();
      state = HardwareState(snapshot: null, display: disp, loading: true);
      tick();
    });
    return const HardwareState(loading: true);
  }

  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final snap = await hardwareSnapshot();
      state = HardwareState(snapshot: snap, display: state.display);
    } catch (e) {
      state = HardwareState(
          snapshot: state.snapshot, display: state.display, error: '$e');
    } finally {
      _busy = false;
    }
  }
}

/// 已安装应用目录：uid -> AppInfo，用于把进程归属到应用。
final appCatalogProvider =
    FutureProvider<Map<int, AppInfo>>((ref) async {
  final apps = await NativeBridge.instance.apps();
  final map = <int, AppInfo>{};
  for (final a in apps) {
    map.putIfAbsent(a.uid, () => a);
  }
  return map;
});
