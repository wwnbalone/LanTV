import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lightweight platform channel bridge replacing heavy native window plugins.
class PlatformBridge {
  PlatformBridge._();

  static const MethodChannel _channel = MethodChannel('lan_iptv/platform');

  static bool? _cachedIsTv;

  /// Returns true on Android TV / Leanback devices.
  static Future<bool> isAndroidTv() async {
    if (_cachedIsTv != null) return _cachedIsTv!;
    if (kIsWeb || !Platform.isAndroid) {
      _cachedIsTv = false;
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>('isAndroidTv');
      _cachedIsTv = result ?? false;
    } catch (_) {
      _cachedIsTv = false;
    }
    return _cachedIsTv!;
  }

  /// Toggles native borderless fullscreen on Windows (and system bars on Android).
  static Future<void> setFullscreen(bool enabled) async {
    if (kIsWeb) return;
    if (Platform.isWindows) {
      try {
        await _channel.invokeMethod<void>('setFullscreen', {'enabled': enabled});
      } catch (_) {}
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(
        enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
  }

  /// Toggles always-on-top window flag on Windows.
  static Future<void> setAlwaysOnTop(bool enabled) async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setAlwaysOnTop', {'enabled': enabled});
    } catch (_) {}
  }

  /// Sets the native window title on Windows.
  static Future<void> setWindowTitle(String title) async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setWindowTitle', {'title': title});
    } catch (_) {}
  }
}
