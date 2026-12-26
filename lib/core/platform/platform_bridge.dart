import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/app_version_info.dart';

/// Lightweight platform channel bridge for window controls, Android PiP,
/// and modern Android MediaSession foreground notifications.
class PlatformBridge {
  PlatformBridge._();

  static const MethodChannel _channel = MethodChannel('lan_iptv/platform');

  static bool? _cachedIsTv;
  static bool? _cachedPipSupported;
  static AppVersionInfo? _cachedAppVersion;
  static bool _handlerInitialized = false;
  static bool _notificationPermissionRequested = false;

  static final ValueNotifier<bool> isInPipMode = ValueNotifier<bool>(false);
  static final ValueNotifier<int> _openPlayerSignal = ValueNotifier<int>(0);
  static bool _pendingOpenPlayer = false;
  static void Function(String action)? _onMediaAction;
  static VoidCallback? _onPipDismissed;

  static ValueListenable<int> get openPlayerSignal => _openPlayerSignal;
  static bool get hasPendingOpenPlayer => _pendingOpenPlayer;

  static void requestOpenPlayer() {
    _pendingOpenPlayer = true;
    _openPlayerSignal.value++;
  }

  static bool consumeOpenPlayerRequest() {
    if (!_pendingOpenPlayer) return false;
    _pendingOpenPlayer = false;
    return true;
  }

  @visibleForTesting
  static void resetCache() {
    _cachedIsTv = null;
    _cachedPipSupported = null;
    _cachedAppVersion = null;
    _notificationPermissionRequested = false;
    _pendingOpenPlayer = false;
    _openPlayerSignal.value = 0;
    isInPipMode.value = false;
  }

  /// Registers the incoming platform method call handler once.
  static void ensureCallHandlerInitialized() {
    if (_handlerInitialized) return;
    _handlerInitialized = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onPipModeChanged':
          final args = call.arguments;
          if (args is Map) {
            final inPip = args['inPip'] == true;
            final dismissed = args['dismissed'] == true;
            isInPipMode.value = inPip;
            if (dismissed) {
              _onPipDismissed?.call();
            }
          }
          break;
        case 'onMediaAction':
          final args = call.arguments;
          if (args is Map) {
            final action = args['action'];
            if (action is String && action.isNotEmpty) {
              _onMediaAction?.call(action);
            }
          }
          break;
        case 'onOpenPlayerRequested':
          requestOpenPlayer();
          break;
      }
    });
  }

  /// Checks and consumes any pending native Android notification tap that
  /// launched the activity before Flutter finished attaching.
  static Future<bool> consumeNativePendingOpenPlayer() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    ensureCallHandlerInitialized();
    try {
      final pending = await _channel.invokeMethod<bool>(
        'consumePendingOpenPlayerRequest',
      );
      return pending ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Sets callbacks for native Android media notification & PiP actions.
  static void setMediaCallbacks({
    void Function(String action)? onMediaAction,
    VoidCallback? onPipDismissed,
  }) {
    ensureCallHandlerInitialized();
    _onMediaAction = onMediaAction;
    _onPipDismissed = onPipDismissed;
  }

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

  /// Returns true on non-TV Android devices that support Picture-in-Picture.
  static Future<bool> isPipSupported() async {
    if (_cachedPipSupported != null) return _cachedPipSupported!;
    if (kIsWeb || !Platform.isAndroid) {
      _cachedPipSupported = false;
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>('isPipSupported');
      _cachedPipSupported = result ?? false;
    } catch (_) {
      _cachedPipSupported = false;
    }
    return _cachedPipSupported!;
  }

  /// Updates native Android PiP parameters (auto-enter, actions, aspect ratio).
  static Future<void> setPipConfig({
    required bool autoEnter,
    required bool isPlaying,
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    ensureCallHandlerInitialized();
    try {
      await _channel.invokeMethod<void>('setPipConfig', {
        'autoEnter': autoEnter,
        'isPlaying': isPlaying,
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
      });
    } catch (_) {}
  }

  /// Manually requests Android Picture-in-Picture mode.
  static Future<bool> enterPictureInPicture({
    bool? isPlaying,
    int? aspectWidth,
    int? aspectHeight,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    ensureCallHandlerInitialized();
    try {
      final args = <String, Object>{
        'isPlaying': ?isPlaying,
        'aspectWidth': ?aspectWidth,
        'aspectHeight': ?aspectHeight,
      };
      final entered = await _channel.invokeMethod<bool>('enterPip', args);
      return entered ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests Android 13+ notification permission once per app session so the
  /// modern MediaStyle notification card can appear in the shade & lockscreen.
  static Future<void> requestNotificationPermissionIfNeeded() async {
    if (kIsWeb || !Platform.isAndroid || _notificationPermissionRequested) {
      return;
    }
    _notificationPermissionRequested = true;
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } catch (_) {}
  }

  /// Updates or starts the Android foreground MediaStyle notification service.
  static Future<void> updateMediaNotification({
    required String title,
    required String subtitle,
    required String quality,
    required String logoUrl,
    required bool isPlaying,
    required bool isBuffering,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    ensureCallHandlerInitialized();
    try {
      await _channel.invokeMethod<void>('updateMediaNotification', {
        'title': title,
        'subtitle': subtitle,
        'quality': quality,
        'logoUrl': logoUrl,
        'isPlaying': isPlaying,
        'isBuffering': isBuffering,
      });
    } catch (_) {}
  }

  /// Stops the Android foreground MediaStyle notification service.
  static Future<void> stopMediaNotification() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopMediaNotification');
    } catch (_) {}
  }

  /// Reads installed application version metadata from the native platform.
  static Future<AppVersionInfo> getAppVersion() async {
    if (_cachedAppVersion != null) return _cachedAppVersion!;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) {
      return AppVersionInfo.fallback;
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getAppVersion',
      );
      if (raw != null) {
        _cachedAppVersion = AppVersionInfo.fromMap(raw);
        return _cachedAppVersion!;
      }
    } catch (_) {}
    return AppVersionInfo.fallback;
  }

  /// Opens an external HTTP/HTTPS URL using the OS default handler.
  static Future<bool> openUrl(String url) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) {
      return false;
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    try {
      final launched = await _channel.invokeMethod<bool>(
        'openUrl',
        {'url': uri.toString()},
      );
      return launched ?? false;
    } catch (_) {
      return false;
    }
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
