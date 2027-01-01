import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/app_settings.dart';
import '../models/channel.dart';
import '../models/epg_program.dart';
import '../models/playback_state.dart';
import '../models/subscription.dart';
import '../regions/region_registry.dart';
import 'player_engine.dart';

/// High-level IPTV playback state machine handling live zapping, multi-line
/// source switching, catchup playseek resolution, wall-clock seeking for
/// non-seekable RTSP-over-HTTP MPEG-TS streams, and returning to live.
class IptvPlaybackController extends ChangeNotifier {
  IptvPlaybackController({
    required this.engine,
    this.enableWakelock = true,
    this.failoverCooldown = const Duration(milliseconds: 1200),
  }) {
    _sub = engine.stateStream.listen((state) {
      final prevError = _engineState.errorMessage;
      _engineState = state;
      if (state.isPlaying &&
          !state.isBuffering &&
          state.diagnostics.width > 0 &&
          state.diagnostics.height > 0 &&
          state.errorMessage.isEmpty) {
        _failoverCooldownTimer?.cancel();
      }
      final isNewError =
          state.errorMessage.isNotEmpty && state.errorMessage != prevError;
      if (isNewError && _shouldAutoFailover(state)) {
        _scheduleAutoFailover();
      }
      notifyListeners();
    });
  }

  final PlayerEngine engine;
  final bool enableWakelock;
  final Duration failoverCooldown;
  StreamSubscription<EngineState>? _sub;

  EngineState _engineState = const EngineState();
  Subscription? _subscription;
  Channel? _currentChannel;
  int _activeSourceIndex = 0;
  PlaybackMode _mode = PlaybackMode.live;
  EpgProgram? _catchupProgram;
  DateTime? _catchupWindowStartUtc;
  String _activeResolvedUrl = '';
  AspectRatioMode _aspectRatioMode = AspectRatioMode.fit;
  AppSettings _settings = const AppSettings();
  bool _showDiagnostics = false;
  bool _isDemoPlayback = false;
  String _statusNotice = '';
  bool _disposed = false;
  Set<int> _triedSourceIndices = {};
  bool _isFailovering = false;
  int _playGeneration = 0;
  bool _isOpeningStream = false;
  Timer? _failoverCooldownTimer;
  DateTime? _lastFailoverAt;

  EngineState get engineState => _engineState;
  Subscription? get subscription => _subscription;
  Channel? get currentChannel => _currentChannel;
  int get activeSourceIndex => _activeSourceIndex;
  PlaybackMode get mode => _mode;
  EpgProgram? get catchupProgram => _catchupProgram;
  DateTime? get catchupWindowStartUtc => _catchupWindowStartUtc;
  String get activeResolvedUrl => _activeResolvedUrl;
  AspectRatioMode get aspectRatioMode => _aspectRatioMode;
  AppSettings get settings => _settings;
  bool get showDiagnostics => _showDiagnostics;
  bool get isDemoPlayback => _isDemoPlayback;
  String get statusNotice => _statusNotice;

  ChannelSource? get activeSource {
    final ch = _currentChannel;
    if (ch == null || ch.sources.isEmpty) return null;
    final idx = _activeSourceIndex.clamp(0, ch.sources.length - 1);
    return ch.sources[idx];
  }

  /// Total duration of the current catchup program (or engine duration if VOD/HLS).
  Duration get catchupTotalDuration {
    if (_mode == PlaybackMode.catchup && _catchupProgram != null) {
      return _catchupProgram!.duration;
    }
    return _engineState.duration;
  }

  /// Elapsed position inside the catchup program timeline, combining
  /// `catchupWindowStartUtc` (for MPEG-TS `playseek` reloads) and `engine.position`.
  Duration get catchupTimelinePosition {
    if (_mode != PlaybackMode.catchup || _catchupProgram == null) {
      return _engineState.position;
    }
    final windowStart = _catchupWindowStartUtc ?? _catchupProgram!.startUtc;
    final baseOffset = windowStart.difference(_catchupProgram!.startUtc);
    final total = _catchupProgram!.duration;
    final combined = baseOffset + _engineState.position;
    if (combined.isNegative) return Duration.zero;
    if (total > Duration.zero && combined > total) return total;
    return combined;
  }

  /// True when the active catchup stream supports native player seeking (e.g. HLS).
  bool get isNativeSeekable {
    final lower = _activeResolvedUrl.toLowerCase();
    return lower.contains('.m3u8') && _engineState.duration > Duration.zero;
  }

  void clearStatusNotice() {
    if (_statusNotice.isEmpty) return;
    _statusNotice = '';
    notifyListeners();
  }

  /// Syncs updated channel metadata (e.g. `isFavorite`, `preferredSourceIndex`,
  /// refreshed logo/group) into the currently playing channel without interrupting playback.
  void syncChannelMetadata(Channel updated) {
    if (_currentChannel?.id != null && _currentChannel!.id == updated.id) {
      _currentChannel = updated;
      notifyListeners();
    }
  }

  void updateSettings(AppSettings settings) {
    final ratioChanged = settings.defaultAspectRatio != _settings.defaultAspectRatio;
    _settings = settings;
    if (ratioChanged) {
      _aspectRatioMode = settings.defaultAspectRatio;
    }
    engine.applySettings(settings, mode: _mode);
    notifyListeners();
  }

  /// Returns true when [rawMessage] represents a fatal error worthy of
  /// switching away from the currently selected quality/source line.
  static bool isFatalFailoverError(String rawMessage, EngineState state) {
    final lower = rawMessage.trim().toLowerCase();
    if (lower.isEmpty) return false;

    const nonFatalDecoderTokens = [
      'error while decoding',
      'invalid data found',
      'non-existing pps',
      'hwdec',
      'hardware decoding',
      'concealing',
      'missing picture',
      'could not open codec',
      'error submitting packet',
      'decode_slice_header',
      'co located pocs',
      'no frame',
      'invalid parameter for',
      'error parsing option',
      'error setting option',
      'option not found',
      'unknown option',
      'property not found',
      'error setting property',
    ];
    for (final token in nonFatalDecoderTokens) {
      if (lower.contains(token)) return false;
    }

    final hasDecodedPlayback = state.isPlaying &&
        !state.isBuffering &&
        state.diagnostics.width > 0 &&
        state.diagnostics.height > 0;
    if (hasDecodedPlayback) {
      const fatalNetworkTokens = [
        '500',
        '502',
        '503',
        '504',
        '400',
        '401',
        '403',
        '404',
        '410',
        'timeout',
        'timed out',
        'refused',
        'failed to open',
        'unable to open',
        'connection reset',
        'connection closed',
        'broken pipe',
        'unreachable',
        'no route',
        'could not resolve',
        'end of file',
        'eof',
        'tcp:',
        'http',
        'server returned',
      ];
      for (final token in fatalNetworkTokens) {
        if (lower.contains(token)) return true;
      }
      return false;
    }

    return true;
  }

  bool _shouldAutoFailover(EngineState state) {
    if (_isFailovering || _isOpeningStream || _isDemoPlayback || _disposed) {
      return false;
    }
    if (!_settings.autoFailover || _mode != PlaybackMode.live) return false;
    if (!isFatalFailoverError(state.errorMessage, state)) return false;
    final ch = _currentChannel;
    if (ch == null || ch.sources.length <= 1) return false;
    return _triedSourceIndices.length < ch.sources.length;
  }

  void _scheduleAutoFailover() {
    final gen = _playGeneration;
    final last = _lastFailoverAt;
    if (last == null || failoverCooldown <= Duration.zero) {
      _failoverCooldownTimer?.cancel();
      unawaited(_performAutoFailover(generation: gen));
      return;
    }
    final elapsed = DateTime.now().difference(last);
    if (elapsed >= failoverCooldown) {
      _failoverCooldownTimer?.cancel();
      unawaited(_performAutoFailover(generation: gen));
      return;
    }
    final remaining = failoverCooldown - elapsed;
    _failoverCooldownTimer?.cancel();
    _failoverCooldownTimer = Timer(remaining, () {
      if (!_disposed &&
          gen == _playGeneration &&
          _shouldAutoFailover(_engineState)) {
        unawaited(_performAutoFailover(generation: gen));
      }
    });
  }

  Future<void> _performAutoFailover({required int generation}) async {
    if (generation != _playGeneration || _disposed) return;
    final sub = _subscription;
    final ch = _currentChannel;
    if (sub == null || ch == null || ch.sources.length <= 1) return;
    final prevIdx = _activeSourceIndex;
    _triedSourceIndices.add(prevIdx);

    int? nextIdx;
    for (var offset = 1; offset < ch.sources.length; offset++) {
      final candidate = (prevIdx + offset) % ch.sources.length;
      if (!_triedSourceIndices.contains(candidate)) {
        nextIdx = candidate;
        break;
      }
    }
    if (nextIdx == null) return;

    final prevTag = ch.sources[prevIdx].displayTag;
    final nextTag = ch.sources[nextIdx].displayTag;
    final expectedNextGen = _playGeneration + 1;
    _lastFailoverAt = DateTime.now();
    _isFailovering = true;
    try {
      await playLive(
        subscription: sub,
        channel: ch,
        sourceIndex: nextIdx,
        preserveTried: true,
      );
      if (!_disposed &&
          _playGeneration == expectedNextGen &&
          _currentChannel?.id == ch.id &&
          _activeSourceIndex == nextIdx) {
        _statusNotice = '$prevTag 暂不可用，已自动切换至 $nextTag';
        notifyListeners();
      }
    } finally {
      _isFailovering = false;
    }
  }

  void toggleDiagnostics() {
    _showDiagnostics = !_showDiagnostics;
    notifyListeners();
  }

  void cycleAspectRatio() {
    final values = AspectRatioMode.values;
    final nextIdx = (values.indexOf(_aspectRatioMode) + 1) % values.length;
    _aspectRatioMode = values[nextIdx];
    notifyListeners();
  }

  void cycleDeinterlace() {
    final values = DeinterlaceMode.values;
    final nextIdx =
        (values.indexOf(_settings.deinterlaceMode) + 1) % values.length;
    _settings = _settings.copyWith(deinterlaceMode: values[nextIdx]);
    engine.applySettings(_settings, mode: _mode);
    notifyListeners();
  }

  Future<void> playLive({
    required Subscription subscription,
    required Channel channel,
    int? sourceIndex,
    bool preserveTried = false,
  }) async {
    final gen = ++_playGeneration;
    _failoverCooldownTimer?.cancel();
    _subscription = subscription;
    _currentChannel = channel;
    _mode = PlaybackMode.live;
    _catchupProgram = null;
    _catchupWindowStartUtc = null;
    _isDemoPlayback = subscription.isDemo;

    if (channel.sources.isEmpty) {
      _activeResolvedUrl = '';
      _triedSourceIndices = {};
      _isOpeningStream = false;
      _statusNotice = '该频道没有可用播放线路';
      notifyListeners();
      return;
    }

    _activeSourceIndex =
        (sourceIndex ?? channel.preferredSourceIndex).clamp(0, channel.sources.length - 1);
    if (preserveTried) {
      _triedSourceIndices.add(_activeSourceIndex);
    } else {
      _triedSourceIndices = {_activeSourceIndex};
      _lastFailoverAt = null;
    }
    final src = channel.sources[_activeSourceIndex];
    final adapter = RegionRegistry.byId(subscription.regionId);
    final resolvedUrl = adapter.rewriteLiveUrl(src.url, subscription.relayConfig);
    final headers = adapter.buildPlaybackHeaders(
      relay: subscription.relayConfig,
      subscriptionUserAgent: subscription.userAgent,
      sourceHeaders: src.headers,
      isCatchup: false,
    );

    _activeResolvedUrl = resolvedUrl;
    if (!preserveTried) {
      _statusNotice =
          subscription.isDemo ? '演示模式 · 实际请求地址已生成（离线未连接转发网关）' : '';
    }
    notifyListeners();

    await _enableScreenWake(true);
    if (!subscription.isDemo && gen == _playGeneration && !_disposed) {
      _isOpeningStream = true;
      try {
        await engine.openStream(
          url: resolvedUrl,
          headers: headers,
          mode: PlaybackMode.live,
          settings: _settings,
        );
      } finally {
        if (gen == _playGeneration) {
          _isOpeningStream = false;
        }
      }
    }
  }

  /// Switches to another source line of the current channel (supports manual & failover).
  Future<void> switchSource(int index) async {
    final sub = _subscription;
    final ch = _currentChannel;
    if (sub == null || ch == null || ch.sources.isEmpty) return;
    final safeIdx = index.clamp(0, ch.sources.length - 1);
    if (_mode == PlaybackMode.catchup && _catchupProgram != null) {
      _activeSourceIndex = safeIdx;
      await playCatchup(
        subscription: sub,
        channel: ch,
        program: _catchupProgram!,
        startOverrideUtc: _catchupWindowStartUtc,
      );
      return;
    }
    await playLive(subscription: sub, channel: ch, sourceIndex: safeIdx);
  }

  /// Switches to the next available source line when playback fails.
  Future<bool> failoverToNextSource() async {
    final ch = _currentChannel;
    if (ch == null || ch.sources.length <= 1) return false;
    final nextIdx = (_activeSourceIndex + 1) % ch.sources.length;
    await switchSource(nextIdx);
    return true;
  }

  /// Starts catchup/replay playback for [program] on [channel].
  Future<void> playCatchup({
    required Subscription subscription,
    required Channel channel,
    required EpgProgram program,
    DateTime? startOverrideUtc,
  }) async {
    final gen = ++_playGeneration;
    _failoverCooldownTimer?.cancel();
    _subscription = subscription;
    _currentChannel = channel;
    _mode = PlaybackMode.catchup;
    _catchupProgram = program;
    _isDemoPlayback = subscription.isDemo;

    final startUtc = (startOverrideUtc ?? program.startUtc).toUtc();
    final endUtc = program.endUtc.toUtc();
    _catchupWindowStartUtc = startUtc;

    if (channel.sources.isEmpty) {
      _activeResolvedUrl = '';
      _isOpeningStream = false;
      _statusNotice = '该频道没有可用回看源';
      notifyListeners();
      return;
    }

    _activeSourceIndex = _activeSourceIndex.clamp(0, channel.sources.length - 1);
    final src = channel.sources[_activeSourceIndex];
    final adapter = RegionRegistry.byId(subscription.regionId);
    final resolvedUrl = adapter.resolveCatchupUrl(
      channel: channel,
      source: src,
      startUtc: startUtc,
      endUtc: endUtc,
      relay: subscription.relayConfig,
    );
    final headers = adapter.buildPlaybackHeaders(
      relay: subscription.relayConfig,
      subscriptionUserAgent: subscription.userAgent,
      sourceHeaders: src.headers,
      isCatchup: true,
    );

    _activeResolvedUrl = resolvedUrl;
    _statusNotice = subscription.isDemo ? '演示模式 · 回看地址已按北京联通规则生成' : '';
    notifyListeners();

    await _enableScreenWake(true);
    if (!subscription.isDemo && gen == _playGeneration && !_disposed) {
      _isOpeningStream = true;
      try {
        await engine.openStream(
          url: resolvedUrl,
          headers: headers,
          mode: PlaybackMode.catchup,
          settings: _settings,
        );
      } finally {
        if (gen == _playGeneration) {
          _isOpeningStream = false;
        }
      }
    }
  }

  /// Seeks inside the active catchup program.
  ///
  /// Uses native `engine.seek()` for seekable HLS streams; for typical rtp2httpd
  /// RTSP-over-HTTP MPEG-TS streams, recomputes a fresh `playseek` window starting
  /// at `program.startUtc + targetOffset` and re-opens the stream.
  Future<void> seekCatchup(Duration targetOffset) async {
    if (_mode != PlaybackMode.catchup || _catchupProgram == null) return;
    final sub = _subscription;
    final ch = _currentChannel;
    if (sub == null || ch == null) return;

    final total = _catchupProgram!.duration;
    var clamped = targetOffset;
    if (clamped.isNegative) clamped = Duration.zero;
    if (total > Duration.zero && clamped > total - const Duration(seconds: 5)) {
      clamped = total - const Duration(seconds: 5);
      if (clamped.isNegative) clamped = Duration.zero;
    }

    if (isNativeSeekable && !sub.isDemo) {
      await engine.seek(clamped);
      return;
    }

    final newStartUtc = _catchupProgram!.startUtc.toUtc().add(clamped);
    await playCatchup(
      subscription: sub,
      channel: ch,
      program: _catchupProgram!,
      startOverrideUtc: newStartUtc,
    );
  }

  /// Returns from catchup playback back to the live stream of the current channel.
  Future<void> returnToLive() async {
    final sub = _subscription;
    final ch = _currentChannel;
    if (sub == null || ch == null) return;
    await playLive(
      subscription: sub,
      channel: ch,
      sourceIndex: _activeSourceIndex,
    );
  }

  Future<void> togglePlayPause() => engine.togglePlayPause();
  Future<void> setVolume(double volume) => engine.setVolume(volume);
  Future<void> setAudioTrack(String trackId) => engine.setAudioTrack(trackId);

  Future<void> stop() async {
    await _enableScreenWake(false);
    await engine.stop();
  }

  /// Stops playback and resets the active channel/subscription selection.
  Future<void> clearCurrentChannel() async {
    _playGeneration++;
    _failoverCooldownTimer?.cancel();
    _isOpeningStream = false;
    _isFailovering = false;
    _lastFailoverAt = null;
    _currentChannel = null;
    _subscription = null;
    _activeSourceIndex = 0;
    _mode = PlaybackMode.live;
    _catchupProgram = null;
    _catchupWindowStartUtc = null;
    _activeResolvedUrl = '';
    _triedSourceIndices = {};
    _statusNotice = '';
    _isDemoPlayback = false;
    await stop();
    notifyListeners();
  }

  Widget buildVideoView() =>
      engine.buildVideoView(aspectRatioMode: _aspectRatioMode);

  Future<void> _enableScreenWake(bool enabled) async {
    if (!enableWakelock) return;
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _failoverCooldownTimer?.cancel();
    _sub?.cancel();
    if (enableWakelock) {
      WakelockPlus.disable().catchError((_) {});
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }
}
