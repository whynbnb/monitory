import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import '../core/native_bridge.dart';

/// 应用图标缓存。
///
/// 原生侧负责提取与磁盘持久化（`<cacheDir>/icons/*.png`），这里缓存**解码后**
/// 的 `ui.Image`，避免滚动时反复解码，并合并同一包名的并发请求。
class IconRepository {
  IconRepository._();

  static final IconRepository instance = IconRepository._();

  final Map<String, ui.Image> _images = {};
  final _pending = <String, Future<ui.Image?>>{};
  static const _max = 320;

  ui.Image? imageFor(String packageName) => _images[packageName];

  Future<ui.Image?> load(String packageName) {
    final cached = _images[packageName];
    if (cached != null) return Future.value(cached);
    final inFlight = _pending[packageName];
    if (inFlight != null) return inFlight;

    final future = _fetch(packageName).whenComplete(() {
      _pending.remove(packageName);
    });
    _pending[packageName] = future;
    return future;
  }

  Future<ui.Image?> _fetch(String packageName) async {
    try {
      final dataUrl = await NativeBridge.instance.icon(packageName);
      if (dataUrl == null || dataUrl.isEmpty) return null;
      final comma = dataUrl.indexOf(',');
      if (comma < 0) return null;
      final bytes = base64Decode(dataUrl.substring(comma + 1));
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      _evict();
      _images[packageName] = image;
      return image;
    } catch (_) {
      return null;
    }
  }

  void _evict() {
    while (_images.length >= _max) {
      final key = _images.keys.first;
      _images.remove(key)?.dispose();
    }
  }
}
