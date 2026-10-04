import 'dart:math' as math;

/// 字节/容量与其它展示格式化工具。
class Fmt {
  static String bytes(num b, {int digits = 1}) {
    if (b <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    var v = b.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(i == 0 ? 0 : digits)} ${units[i]}';
  }

  /// 入参为 KB。
  static String kb(num kb, {int digits = 1}) => bytes(kb * 1024, digits: digits);

  static String percent(num v, {int digits = 1}) =>
      '${v.toStringAsFixed(digits)}%';

  /// 浮点安全展示（去掉无意义的 .0）
  static String num2(num v, {int digits = 1}) {
    final s = v.toStringAsFixed(digits);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  static String hz(num khz) {
    if (khz <= 0) return '—';
    if (khz >= 1000000) return '${(khz / 1000000).toStringAsFixed(2)} GHz';
    return '${(khz / 1000).toStringAsFixed(0)} MHz';
  }

  static String duration(num seconds) {
    if (seconds <= 0) return '—';
    final d = seconds ~/ 86400;
    final h = (seconds % 86400) ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (d > 0) return '$d 天 $h 小时';
    if (h > 0) return '$h 小时 $m 分';
    if (m > 0) return '$m 分 ${s.toInt()} 秒';
    return '${s.toInt()} 秒';
  }

  static String uptime(num seconds) => duration(seconds);

  static String signed(num v, {int digits = 1}) =>
      '${v > 0 ? '+' : ''}${num2(v, digits: digits)}';
}

/// 颜色映射：按百分比返回从绿到红的颜色索引（0..1）。
double clamp01(num v) => (v / 100).clamp(0, 1).toDouble();

/// 进程状态中文说明。
String stateLabel(String s) {
  switch (s) {
    case 'R':
      return '运行';
    case 'S':
      return '可中断睡眠';
    case 'D':
      return '不可中断';
    case 'Z':
      return '僵尸';
    case 'T':
      return '已停止';
    case 'I':
      return '空闲';
    case 't':
      return '跟踪停止';
    case 'X':
      return '已死亡';
    default:
      return s.isEmpty ? '未知' : s;
  }
}

/// oom 级别中文。
String oomLabel(String l) {
  switch (l) {
    case 'persistent':
      return '常驻';
    case 'foreground':
      return '前台';
    case 'service':
      return '服务';
    case 'perceptible':
      return '可感知';
    case 'cached':
      return '缓存';
    case 'background':
      return '后台';
    case 'lowmem':
      return '低内存';
    default:
      return l.isEmpty ? '—' : l;
  }
}

/// 进程名简化：去掉包名前缀路径。
String shortName(String name) {
  final n = name.split('/').last;
  return n.length > 40 ? '${n.substring(0, 38)}…' : n;
}

int compareSmart(String a, String b) {
  final na = int.tryParse(a);
  final nb = int.tryParse(b);
  if (na != null && nb != null) return na.compareTo(nb);
  return a.toLowerCase().compareTo(b.toLowerCase());
}

double logScale(num v, double max) {
  if (max <= 0) return 0;
  return (math.log(v + 1) / math.log(max + 1)).clamp(0, 1).toDouble();
}
