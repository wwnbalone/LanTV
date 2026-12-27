import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/app_version_info.dart';

/// Semantic haptic feedback types mapped to Android 11/14+ native constants.
enum AndroidHapticType {
  confirm,
  reject,
  segmentTick,
  click,
}

/// Result of inspecting Android's `primaryClipDescription` WITHOUT reading
/// clipboard contents (prevents Android 13+ system paste toast notifications).
@immutable
class ClipboardUrlHint {
  const ClipboardUrlHint({
    this.hasClip = false,
    this.hasUrl = false,
    this.isPending = false,
    this.timestamp = 0,
  });

  final bool hasClip;
  final bool hasUrl;
  final bool isPending;
  final int timestamp;

  static const ClipboardUrlHint empty = ClipboardUrlHint();

  factory ClipboardUrlHint.fromMap(Map<Object?, Object?> map) {
    return ClipboardUrlHint(
      hasClip: map['hasClip'] == true,
      hasUrl: map['hasUrl'] == true,
      isPending: map['isPending'] == true,
      timestamp: (map['timestamp'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Non-location LAN IPv4 routing info read from Android `ConnectivityManager`.
@immutable
class LanNetworkInfo {
  const LanNetworkInfo({
    this.gateways = const [],
    this.localIps = const [],
    this.dnsServers = const [],
    this.isWifi = false,
  });

  final List<String> gateways;
  final List<String> localIps;
  final List<String> dnsServers;
  final bool isWifi;

  static const LanNetworkInfo empty = LanNetworkInfo();

  factory LanNetworkInfo.fromMap(Map<Object?, Object?> map) {
    List<String> readStrings(String key) {
      final raw = map[key];
      if (raw is List) {
        return raw
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
      return const [];
    }

    return LanNetworkInfo(
      gateways: readStrings('gateways'),
      localIps: readStrings('localIps'),
      dnsServers: readStrings('dnsServers'),
      isWifi: map['isWifi'] == true,
    );
  }
}

/// HTTP service discovered on the LAN via Android `NsdManager` (mDNS).
@immutable
class DiscoveredMdnsService {
  const DiscoveredMdnsService({
    required this.name,
    required this.host,
    required this.port,
  });

  final String name;
  final String host;
  final int port;

  factory DiscoveredMdnsService.fromMap(Map<Object?, Object?> map) {
    return DiscoveredMdnsService(
      name: (map['name']?.toString() ?? 'HTTP').trim(),
      host: (map['host']?.toString() ?? '').trim(),
      port: (map['port'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Local playlist file copied into app-private storage via Android SAF.
@immutable
class PickedPlaylistFile {
  const PickedPlaylistFile({
    required this.path,
    required this.name,
    this.size = 0,
  });

  final String path;
  final String name;
  final int size;

  factory PickedPlaylistFile.fromMap(Map<Object?, Object?> map) {
    return PickedPlaylistFile(
      path: (map['path']?.toString() ?? '').trim(),
      name: (map['name']?.toString() ?? 'playlist.m3u').trim(),
      size: (map['size'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Shared URL or copied playlist file received via Android `ACTION_SEND`/`ACTION_VIEW`.
@immutable
class SharedSourcePayload {
  const SharedSourcePayload({
    required this.kind,
    required this.value,
    this.name = '',
  });

  /// `'url'` or `'file'`.
  final String kind;
  final String value;
  final String name;

  bool get isFile => kind == 'file';

  factory SharedSourcePayload.fromMap(Map<Object?, Object?> map) {
    return SharedSourcePayload(
      kind: (map['kind']?.toString() ?? 'url').trim(),
      value: (map['value']?.toString() ?? '').trim(),
      name: (map['name']?.toString() ?? '').trim(),
    );
  }
}

/// Lightweight platform channel bridge for window controls, Android PiP,
/// Android 12–16 source input helpers, dynamic wallpaper color, and
/// modern Android MediaSession foreground notifications.
class PlatformBridge {
  PlatformBridge._();

  static const MethodChannel _channel = MethodChannel('lan_iptv/platform');

  static bool? _cachedIsTv;
  static bool? _cachedPipSupported;
  static AppVersionInfo? _cachedAppVersion;
  static int? _cachedDynamicSeedColor;
  static bool _dynamicSeedQueried = false;
  static bool _handlerInitialized = false;
  static bool _notificationPermissionRequested = false;

  static final ValueNotifier<bool> isInPipMode = ValueNotifier<bool>(false);
  static final ValueNotifier<int> _openPlayerSignal = ValueNotifier<int>(0);
  static final ValueNotifier<int> _sharedSourceSignal = ValueNotifier<int>(0);
  static bool _pendingOpenPlayer = false;
  static SharedSourcePayload? _pendingSharedSource;
  static void Function(String action)? _onMediaAction;
  static VoidCallback? _onPipDismissed;

  static ValueListenable<int> get openPlayerSignal => _openPlayerSignal;
  static bool get hasPendingOpenPlayer => _pendingOpenPlayer;

  static ValueListenable<int> get sharedSourceSignal => _sharedSourceSignal;
  static SharedSourcePayload? get pendingSharedSource => _pendingSharedSource;

  static void requestOpenPlayer() {
    _pendingOpenPlayer = true;
    _openPlayerSignal.value++;
  }

  static bool consumeOpenPlayerRequest() {
    if (!_pendingOpenPlayer) return false;
    _pendingOpenPlayer = false;
    return true;
  }

  static void deliverSharedSource(SharedSourcePayload payload) {
    if (payload.value.trim().isEmpty) return;
    _pendingSharedSource = payload;
    _sharedSourceSignal.value++;
  }

  static SharedSourcePayload? consumeSharedSource() {
    final current = _pendingSharedSource;
    _pendingSharedSource = null;
    return current;
  }

  @visibleForTesting
  static void resetCache() {
    _cachedIsTv = null;
    _cachedPipSupported = null;
    _cachedAppVersion = null;
    _cachedDynamicSeedColor = null;
    _dynamicSeedQueried = false;
    _notificationPermissionRequested = false;
    _pendingOpenPlayer = false;
    _pendingSharedSource = null;
    _openPlayerSignal.value = 0;
    _sharedSourceSignal.value = 0;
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
        case 'onSharedSourceReceived':
          final args = call.arguments;
          if (args is Map) {
            deliverSharedSource(SharedSourcePayload.fromMap(args));
          }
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

  /// Checks and consumes any pending Android Share/View source payload queued
  /// before Flutter finished attaching.
  static Future<SharedSourcePayload?> consumeNativePendingSharedSource() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    ensureCallHandlerInitialized();
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'consumePendingSharedSource',
      );
      if (raw == null) return null;
      final payload = SharedSourcePayload.fromMap(raw);
      return payload.value.isEmpty ? null : payload;
    } catch (_) {
      return null;
    }
  }

  /// Reads Android 12+ Material You wallpaper accent seed color (ARGB int).
  static Future<Color?> getDynamicSeedColor() async {
    if (_dynamicSeedQueried) {
      return _cachedDynamicSeedColor != null
          ? Color(_cachedDynamicSeedColor!)
          : null;
    }
    if (kIsWeb || !Platform.isAndroid) {
      _dynamicSeedQueried = true;
      return null;
    }
    try {
      final raw = await _channel.invokeMethod<int>('getDynamicSeedColor');
      _cachedDynamicSeedColor = raw;
      _dynamicSeedQueried = true;
      return raw != null ? Color(raw) : null;
    } catch (_) {
      return null;
    }
  }

  /// Inspects Android `primaryClipDescription` for URL classification without
  /// reading clipboard text or triggering the Android 13+ paste toast.
  static Future<ClipboardUrlHint> inspectClipboardUrlHint() async {
    if (kIsWeb || !Platform.isAndroid) return ClipboardUrlHint.empty;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'inspectClipboardUrlHint',
      );
      if (raw == null) return ClipboardUrlHint.empty;
      return ClipboardUrlHint.fromMap(raw);
    } catch (_) {
      return ClipboardUrlHint.empty;
    }
  }

  /// Queries active non-VPN Wi-Fi/Ethernet IPv4 gateways without location permission.
  static Future<LanNetworkInfo> getLanNetworkInfo() async {
    if (kIsWeb || !Platform.isAndroid) return LanNetworkInfo.empty;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getLanNetworkInfo',
      );
      if (raw == null) return LanNetworkInfo.empty;
      return LanNetworkInfo.fromMap(raw);
    } catch (_) {
      return LanNetworkInfo.empty;
    }
  }

  /// Discovers `_http._tcp.` services on the LAN via Android `NsdManager`.
  static Future<List<DiscoveredMdnsService>> discoverLanMdnsServices({
    int timeoutMs = 1600,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>(
        'discoverLanMdnsServices',
        {'timeoutMs': timeoutMs},
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(DiscoveredMdnsService.fromMap)
          .where((s) => s.host.isNotEmpty && s.port > 0)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Launches Android SAF document picker and copies the selected playlist
  /// into app-private storage.
  static Future<PickedPlaylistFile?> pickPlaylistFile() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'pickPlaylistFile',
      );
      if (raw == null) return null;
      final picked = PickedPlaylistFile.fromMap(raw);
      return picked.path.isEmpty ? null : picked;
    } catch (_) {
      return null;
    }
  }

  /// Triggers an Android 11/14+ semantic haptic feedback pulse.
  static Future<void> performHaptic(AndroidHapticType type) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('performHaptic', {'type': type.name});
    } catch (_) {}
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
