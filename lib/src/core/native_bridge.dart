import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// 单个提权通道的探测状态。
class ProviderStatus {
  final String method;
  final int level;
  final bool installed;
  final bool running;
  final bool granted;
  final bool available;
  final String detail;

  const ProviderStatus({
    required this.method,
    required this.level,
    required this.installed,
    required this.running,
    required this.granted,
    required this.available,
    required this.detail,
  });

  factory ProviderStatus.fromJson(Map<String, dynamic> j) => ProviderStatus(
        method: j['method'] as String? ?? 'unknown',
        level: (j['level'] as num?)?.toInt() ?? 0,
        installed: j['installed'] as bool? ?? false,
        running: j['running'] as bool? ?? false,
        granted: j['granted'] as bool? ?? false,
        available: j['available'] as bool? ?? false,
        detail: j['detail'] as String? ?? '',
      );

  String get displayName => switch (method) {
        'root' => 'Root',
        'dhizuku' => 'Dhizuku',
        'shizuku' => 'Shizuku',
        'adb' => 'ADB',
        _ => '普通权限',
      };
}

/// 整体提权状态。
class PrivilegeStatus {
  final List<ProviderStatus> providers;
  final String activeMethod;
  final int activeLevel;
  final bool elevated;

  const PrivilegeStatus({
    required this.providers,
    required this.activeMethod,
    required this.activeLevel,
    required this.elevated,
  });

  factory PrivilegeStatus.normal() => const PrivilegeStatus(
        providers: [],
        activeMethod: 'normal',
        activeLevel: 0,
        elevated: false,
      );

  factory PrivilegeStatus.fromJson(Map<String, dynamic> j) => PrivilegeStatus(
        providers: (j['providers'] as List<dynamic>? ?? [])
            .map((e) => ProviderStatus.fromJson(e as Map<String, dynamic>))
            .toList(),
        activeMethod: j['activeMethod'] as String? ?? 'normal',
        activeLevel: (j['activeLevel'] as num?)?.toInt() ?? 0,
        elevated: j['elevated'] as bool? ?? false,
      );

  String get activeName => switch (activeMethod) {
        'root' => 'Root',
        'dhizuku' => 'Dhizuku',
        'shizuku' => 'Shizuku',
        'adb' => 'ADB',
        _ => '普通权限',
      };
}

/// shell 执行结果。
class ShellOutcome {
  final bool ok;
  final String stdout;
  final String stderr;
  final int code;

  const ShellOutcome({
    required this.ok,
    required this.stdout,
    required this.stderr,
    required this.code,
  });

  factory ShellOutcome.fromJson(Map<String, dynamic> j) => ShellOutcome(
        ok: j['ok'] as bool? ?? false,
        stdout: j['stdout'] as String? ?? '',
        stderr: j['stderr'] as String? ?? '',
        code: (j['code'] as num?)?.toInt() ?? -1,
      );
}

/// 屏幕信息（由 Android 侧提供）。
class DisplayMetricsInfo {
  final int width;
  final int height;
  final double density;
  final double refreshRate;
  final String name;

  const DisplayMetricsInfo({
    required this.width,
    required this.height,
    required this.density,
    required this.refreshRate,
    required this.name,
  });

  factory DisplayMetricsInfo.fromJson(Map<String, dynamic> j) => DisplayMetricsInfo(
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        density: (j['density'] as num?)?.toDouble() ?? 0,
        refreshRate: (j['refreshRate'] as num?)?.toDouble() ?? 0,
        name: j['name'] as String? ?? '',
      );
}

/// 应用自身构建信息（由 Android 侧提供）。
class AppBuildInfo {
  final String packageName;
  final String versionName;
  final int versionCode;
  final String label;

  const AppBuildInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.label,
  });

  factory AppBuildInfo.fromJson(Map<String, dynamic> j) => AppBuildInfo(
        packageName: j['packageName'] as String? ?? '',
        versionName: j['versionName'] as String? ?? '',
        versionCode: (j['versionCode'] as num?)?.toInt() ?? 0,
        label: j['label'] as String? ?? '',
      );
}

/// 与 Android 原生层（Shizuku/Dhizuku/adb/root）通信的桥。
class NativeBridge {
  NativeBridge._();

  static final NativeBridge instance = NativeBridge._();

  static const _priv = MethodChannel('me.whynbnb.monitory/priv');
  static const _sys = MethodChannel('me.whynbnb.monitory/sys');

  Future<PrivilegeStatus> status() async {
    try {
      final raw = await _priv.invokeMethod<String>('status');
      if (raw == null) return PrivilegeStatus.normal();
      return PrivilegeStatus.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PrivilegeStatus.normal();
    }
  }

  /// 通过当前生效的提权通道执行命令。
  Future<ShellOutcome> exec(String command, {int timeoutMs = 8000}) async {
    try {
      final raw = await _priv.invokeMethod<String>('exec', {
        'command': command,
        'timeoutMs': timeoutMs,
      });
      if (raw == null) {
        return const ShellOutcome(
            ok: false, stdout: '', stderr: '无返回值', code: -1);
      }
      return ShellOutcome.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      return ShellOutcome(ok: false, stdout: '', stderr: '$e', code: -1);
    }
  }

  /// 提权通道下的进程表文本；无提权返回 null。
  Future<String?> processTable() async {
    try {
      return await _priv.invokeMethod<String>('processTable');
    } catch (_) {
      return null;
    }
  }

  /// 结束进程；提供包名时走 `am force-stop`。
  Future<ShellOutcome> kill({int? pid, int signal = 9, String? packageName}) async {
    try {
      final raw = await _priv.invokeMethod<String>('kill', {
        'pid': pid,
        'signal': signal,
        'packageName': packageName,
      });
      if (raw == null) {
        return const ShellOutcome(ok: false, stdout: '', stderr: '无返回值', code: -1);
      }
      return ShellOutcome.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      return ShellOutcome(ok: false, stdout: '', stderr: '$e', code: -1);
    }
  }

  /// 请求 Shizuku 授权（弹窗）。
  Future<bool> requestShizukuPermission() async {
    try {
      return await _priv.invokeMethod<bool>('requestPermission', {
            'method': 'shizuku',
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 请求 Dhizuku 授权。
  Future<bool> requestDhizukuPermission() async {
    try {
      return await _priv.invokeMethod<bool>('requestPermission', {
            'method': 'dhizuku',
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 本应用生成的 adb 公钥，可写入设备 adb_keys 完成授权。
  Future<String> adbPublicKey() async {
    try {
      return await _priv.invokeMethod<String>('adbPublicKey') ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<DisplayMetricsInfo?> display() async {
    try {
      final raw = await _sys.invokeMethod<String>('display');
      if (raw == null) return null;
      return DisplayMetricsInfo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// 应用自身的包名、版本与名称。
  Future<AppBuildInfo?> appInfo() async {
    try {
      final raw = await _sys.invokeMethod<String>('appInfo');
      if (raw == null) return null;
      return AppBuildInfo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// 用系统浏览器打开 http/https 链接。
  Future<bool> openUrl(String url) async {
    try {
      return await _sys.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 已安装应用列表（包名 / uid / 标签 / 是否系统应用）。
  Future<List<AppInfo>> apps() async {
    try {
      final raw = await _priv.invokeMethod<String>('apps');
      if (raw == null) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => AppInfo.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// 获取应用图标（`data:image/png;base64,...`），无则返回 null。
  Future<String?> icon(String packageName) async {
    try {
      return await _priv
          .invokeMethod<String>('icon', {'packageName': packageName});
    } catch (_) {
      return null;
    }
  }
}

/// 已安装应用信息。
class AppInfo {
  final String packageName;
  final int uid;
  final String label;
  final bool system;
  final String versionName;
  final bool enabled;

  const AppInfo({
    required this.packageName,
    required this.uid,
    required this.label,
    required this.system,
    required this.versionName,
    required this.enabled,
  });

  factory AppInfo.fromJson(Map<String, dynamic> j) => AppInfo(
        packageName: j['packageName'] as String? ?? '',
        uid: (j['uid'] as num?)?.toInt() ?? -1,
        label: j['label'] as String? ?? '',
        system: j['system'] as bool? ?? false,
        versionName: j['versionName'] as String? ?? '',
        enabled: j['enabled'] as bool? ?? true,
      );
}

/// 应用目录：支持按 uid（进程归属）与按包名前缀（图标缓存）查询。
class AppCatalog {
  final Map<int, AppInfo> byUid;
  final List<AppInfo> _byPackage;

  AppCatalog(this.byUid, this._byPackage);

  static final empty = AppCatalog(const {}, const []);

  factory AppCatalog.from(List<AppInfo> apps) {
    final byUid = <int, AppInfo>{};
    for (final a in apps) {
      byUid.putIfAbsent(a.uid, () => a);
    }
    final byPkg = [...apps]
      ..sort((a, b) => b.packageName.length.compareTo(a.packageName.length));
    return AppCatalog(byUid, byPkg);
  }

  AppInfo? byUidOrNull(int uid) => byUid[uid];

  /// 依据进程名/命令行反查所属应用包名（用于图标缓存键）。
  String? packageFor(String name, String cmdline) {
    for (final a in _byPackage) {
      final pkg = a.packageName;
      if (pkg.isEmpty) continue;
      if (name == pkg || name.startsWith(pkg) || cmdline.contains(pkg)) {
        return pkg;
      }
    }
    return null;
  }
}
