import 'package:flutter/material.dart';

/// 按百分比返回“低负载绿 -> 高负载红”的语义色。
Color loadColor(BuildContext context, double percent) {
  final scheme = Theme.of(context).colorScheme;
  final p = (percent / 100).clamp(0.0, 1.0).toDouble();
  if (p < 0.5) {
    return Color.lerp(scheme.tertiary, scheme.primary, p / 0.5)!;
  }
  return Color.lerp(scheme.primary, scheme.error, (p - 0.5) / 0.5)!;
}

/// 统一的圆角与间距。
class Dim {
  static const gap = 12.0;
  static const gapL = 20.0;
  static const radius = 16.0;
  static const radiusS = 10.0;
}

ThemeData buildMonitoryTheme(Brightness brightness, ColorScheme? dynamicScheme) {
  final scheme = dynamicScheme ??
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF3D7EFF),
        brightness: brightness,
      );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Dim.radius),
      ),
      margin: EdgeInsets.zero,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      elevation: 0,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.5),
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Dim.radiusS),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      isDense: true,
    ),
  );
}
