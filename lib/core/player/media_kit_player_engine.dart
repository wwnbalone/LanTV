import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/app_settings.dart';
import '../models/playback_state.dart';
import 'player_engine.dart';

/// Concrete [PlayerEngine] backed by `media_kit` (`libmpv` / FFmpeg).
///
/// Applies strict live vs catchup demuxer cache caps, hardware decoding,
/// deinterlacing (crucial for China IPTV 1080i streams), and reconnect options.
class MediaKitPlayerEngine implements PlayerEngine {
  MediaKitPlayerEngine()
      : _player = Player(
          configuration: const PlayerConfiguration(
            title: 'LanTV',
            bufferSize: 32 * 1024 * 1024,
            libass: false,
          ),
        ) {
    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );
    _subscribe();
  }

  final Player _player;
  late final VideoController _videoController;
  final GlobalKey _videoWidgetKey = GlobalKey();
  final StreamController<EngineState> _controller =
      StreamController<EngineState>.broadcast();
  final List<StreamSubscription<dynamic>> _subs = [];

  EngineState _state = const EngineState();
  String _activeUrl = '';
  String _appliedSettingsSig = '';
  bool _volumeInitialized = false;
  Timer? _metaTimerFast;
  Timer? _metaTimerLate;
  int _streamGeneration = 0;
  bool _isOpeningStream = false;
  bool _inPlayerOpen = false;
  String? _pendingOpenError;
  bool _disposed = false;
  bool? _supportsDeinterlaceAuto;
  DeinterlaceMode _currentDeinterlaceMode = DeinterlaceMode.auto;
  String? _lastAppliedDeinterlaceValue;

  @override
  Stream<EngineState> get stateStream => _controller.stream;

  @override
  EngineState get currentState => _state;

  void _emit(EngineState next) {
    if (_disposed) return;
    _state = next;
    _controller.add(next);
  }

  @visibleForTesting
  static bool parseDeinterlaceAutoSupport({
    required String optionType,
    required String optionChoices,
  }) {
    if (optionType.trim().toLowerCase() == 'flag') return false;
    return optionChoices.toLowerCase().contains('auto');
  }

  @visibleForTesting
  static String resolveDeinterlacePropertyValue({
    required DeinterlaceMode mode,
    required bool supportsAuto,
    bool? isInterlacedFrame,
  }) {
    return switch (mode) {
      DeinterlaceMode.yes => 'yes',
      DeinterlaceMode.no => 'no',
      DeinterlaceMode.auto =>
        supportsAuto ? 'auto' : (isInterlacedFrame == true ? 'yes' : 'no'),
    };
  }

  @visibleForTesting
  static bool isNonFatalConfigError(String text) {
    final lower = text.toLowerCase();
    const configTokens = [
      'invalid parameter for',
      'error parsing option',
      'error setting option',
      'unknown option',
      'option not found',
      'property not found',
      'error setting property',
      "can't set property",
      "can't find option",
    ];
    for (final token in configTokens) {
      if (lower.contains(token)) return true;
    }
    return false;
  }

  @visibleForTesting
  static bool isFatalPlayerLog({
    required String prefix,
    required String level,
    required String text,
  }) {
    final normLevel = level.trim().toLowerCase();
    if (normLevel != 'error' && normLevel != 'fatal') return false;
    final normText = text.trim();
    if (normText.isEmpty) return false;
    if (isNonFatalConfigError(normText)) return false;
    final normPrefix = prefix.trim();
    return normPrefix == 'file' ||
        normPrefix == 'stream' ||
        normPrefix == 'cplayer' ||
        (normPrefix == 'ffmpeg' && _isFatalFfmpegError(normText));
  }

  @visibleForTesting
  static bool isMatchingOpenError(
    String text, {
    required String activeUrl,
  }) {
    if (activeUrl.isNotEmpty && text.contains(activeUrl)) return true;
    final lower = text.toLowerCase();
    if (lower.startsWith('tcp:')) return true;
    const matchTokens = [
      'failed to open',
      'unable to open',
      'http error',
      'server returned',
      'connection refused',
      'refused',
      'timed out',
      'timeout',
      'unreachable',
      'no route',
      'could not resolve',
    ];
    for (final token in matchTokens) {
      if (lower.contains(token)) return true;
    }
    return false;
  }

  static bool _isFatalFfmpegError(String text) {
    if (text.startsWith('tcp:')) return true;
    final lower = text.toLowerCase();
    const fatalTokens = [
      'http',
      'server returned',
      'connection',
      'timed out',
      'timeout',
      'refused',
      'failed to open',
      'unable to open',
      'end of file',
      'broken pipe',
      'unreachable',
      'no route',
      'could not resolve',
      'name or service not known',
    ];
    for (final token in fatalTokens) {
      if (lower.contains(token)) return true;
    }
    return false;
  }

  void _subscribe() {
    _subs.add(_player.stream.playing.listen((playing) {
      _emit(_state.copyWith(isPlaying: playing));
    }));
    _subs.add(_player.stream.buffering.listen((buffering) {
      _emit(_state.copyWith(isBuffering: buffering));
    }));
    _subs.add(_player.stream.position.listen((pos) {
      if (pos > Duration.zero &&
          _state.isPlaying &&
          _state.errorMessage.isNotEmpty) {
        _emit(_state.copyWith(position: pos, errorMessage: ''));
      } else {
        _emit(_state.copyWith(position: pos));
      }
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      _emit(_state.copyWith(duration: dur));
    }));
    _subs.add(_player.stream.volume.listen((vol) {
      _emit(_state.copyWith(volume: vol));
    }));
    // Use structured logs instead of stream.error so non-fatal vd/ad decoder
    // messages (mid-GOP join, hwdec fallback, audio resync), option parsing
    // errors, and old-stream teardown logs during openStream() never trigger
    // false auto-failovers.
    _subs.add(_player.stream.log.listen((log) {
      final level = log.level.trim();
      final text = log.text.trim();
      final prefix = log.prefix.trim();
      if (!isFatalPlayerLog(prefix: prefix, level: level, text: text)) return;
      if (_isOpeningStream) {
        if (_inPlayerOpen && isMatchingOpenError(text, activeUrl: _activeUrl)) {
          _pendingOpenError = text;
        }
        return;
      }
      _emit(
        _state.copyWith(
          isBuffering: false,
          errorMessage: text,
          diagnostics: PlaybackDiagnostics(
            videoCodec: _state.diagnostics.videoCodec,
            audioCodec: _state.diagnostics.audioCodec,
            width: _state.diagnostics.width,
            height: _state.diagnostics.height,
            fps: _state.diagnostics.fps,
            hwdecCurrent: _state.diagnostics.hwdecCurrent,
            bitrateKbps: _state.diagnostics.bitrateKbps,
            activeUrl: _activeUrl,
            lastError: text,
          ),
        ),
      );
    }));
    _subs.add(_player.stream.tracks.listen((tracks) {
      final list = tracks.audio
          .where((t) => t.id != 'no')
          .map(
            (t) => AudioTrackInfo(
              id: t.id,
              title: t.title ?? '',
              language: t.language ?? '',
            ),
          )
          .toList(growable: false);
      _emit(_state.copyWith(audioTracks: list));
    }));
    _subs.add(_player.stream.track.listen((track) {
      _emit(_state.copyWith(selectedAudioTrackId: track.audio.id));
    }));
    _subs.add(_player.stream.videoParams.listen((vp) {
      final nextWidth = vp.w ?? _state.diagnostics.width;
      final nextHeight = vp.h ?? _state.diagnostics.height;
      final hasDecodedSize = (vp.w ?? 0) > 0 && (vp.h ?? 0) > 0;
      _emit(
        _state.copyWith(
          errorMessage: (hasDecodedSize && _state.errorMessage.isNotEmpty)
              ? ''
              : _state.errorMessage,
          diagnostics: PlaybackDiagnostics(
            videoCodec: _state.diagnostics.videoCodec,
            audioCodec: _state.diagnostics.audioCodec,
            width: nextWidth,
            height: nextHeight,
            fps: _state.diagnostics.fps,
            hwdecCurrent: _state.diagnostics.hwdecCurrent,
            bitrateKbps: _state.diagnostics.bitrateKbps,
            activeUrl: _activeUrl,
            lastError: _state.diagnostics.lastError,
          ),
        ),
      );
    }));
    _subs.add(_player.stream.audioParams.listen((ap) {
      _emit(
        _state.copyWith(
          diagnostics: PlaybackDiagnostics(
            videoCodec: _state.diagnostics.videoCodec,
            audioCodec: ap.format ?? _state.diagnostics.audioCodec,
            width: _state.diagnostics.width,
            height: _state.diagnostics.height,
            fps: _state.diagnostics.fps,
            hwdecCurrent: _state.diagnostics.hwdecCurrent,
            bitrateKbps: _state.diagnostics.bitrateKbps,
            activeUrl: _activeUrl,
            lastError: _state.diagnostics.lastError,
          ),
        ),
      );
    }));
  }

  Future<void> _setMpvProperty(String key, String value) async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty(key, value);
      } catch (_) {
        // Ignore unsupported properties on a given libmpv build/platform.
      }
    }
  }

  Future<bool> _detectDeinterlaceAutoSupport() async {
    final cached = _supportsDeinterlaceAuto;
    if (cached != null) return cached;
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      _supportsDeinterlaceAuto = false;
      return false;
    }
    try {
      final optionType = await platform.getProperty('option-info/deinterlace/type');
      final optionChoices =
          await platform.getProperty('option-info/deinterlace/choices');
      final supported = parseDeinterlaceAutoSupport(
        optionType: optionType,
        optionChoices: optionChoices,
      );
      _supportsDeinterlaceAuto = supported;
      return supported;
    } catch (_) {
      _supportsDeinterlaceAuto = false;
      return false;
    }
  }

  Future<void> _applyDeinterlace({bool? isInterlacedFrame}) async {
    final supportsAuto = _supportsDeinterlaceAuto ?? false;
    final target = resolveDeinterlacePropertyValue(
      mode: _currentDeinterlaceMode,
      supportsAuto: supportsAuto,
      isInterlacedFrame: isInterlacedFrame,
    );
    if (target == _lastAppliedDeinterlaceValue) return;
    _lastAppliedDeinterlaceValue = target;
    await _setMpvProperty('deinterlace', target);
  }

  Future<void> _syncDynamicAutoDeinterlace() async {
    if (_currentDeinterlaceMode != DeinterlaceMode.auto ||
        _supportsDeinterlaceAuto != false) {
      return;
    }
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      final raw = (await platform.getProperty('video-frame-info/interlaced'))
          .trim()
          .toLowerCase();
      final bool? isInterlaced = switch (raw) {
        'yes' || 'true' || '1' => true,
        'no' || 'false' || '0' => false,
        _ => null,
      };
      if (isInterlaced != null) {
        await _applyDeinterlace(isInterlacedFrame: isInterlaced);
      }
    } catch (_) {}
  }

  @override
  Future<void> applySettings(
    AppSettings settings, {
    PlaybackMode mode = PlaybackMode.live,
  }) async {
    // Wait for VideoController platform initialization (e.g. AndroidVideoController.create)
    // so it cannot overwrite our mpv properties afterwards.
    try {
      await _videoController.platform.future;
    } catch (_) {}

    _currentDeinterlaceMode = settings.deinterlaceMode;
    final sig =
        '${mode.name}|${settings.hwdecMode.name}|${settings.deinterlaceMode.name}|${settings.cacheProfile.name}|${settings.autoReconnect}';
    if (sig != _appliedSettingsSig) {
      await _setMpvProperty('hwdec', settings.hwdecMode.mpvValue);
      await _detectDeinterlaceAutoSupport();
      if (_currentDeinterlaceMode == DeinterlaceMode.auto &&
          _supportsDeinterlaceAuto == false &&
          _activeUrl.isNotEmpty) {
        if (_lastAppliedDeinterlaceValue == null) {
          await _applyDeinterlace(isInterlacedFrame: false);
        }
        await _syncDynamicAutoDeinterlace();
      } else {
        await _applyDeinterlace();
      }
      await _setMpvProperty('cache', 'yes');
      // 4K HEVC HDR/SDR MPEG-TS streams can have 5-11MB GOP/SPS intervals;
      // FFmpeg stops probing immediately once stream parameters are found,
      // so raising limits preserves fast 1080P zapping while preventing 4K black screens.
      await _setMpvProperty('demuxer-lavf-probesize', '20000000');
      await _setMpvProperty('demuxer-lavf-analyzeduration', '5');

      if (!kIsWeb && Platform.isAndroid) {
        // Avoid OpenGL ES compute-shader stalls on HDR10/HLG streams and
        // direct-rendering buffer mismatches with Android MediaCodec/EGL.
        await _setMpvProperty('hdr-compute-peak', 'no');
        await _setMpvProperty('vd-lavc-dr', 'no');
      }

      if (mode == PlaybackMode.catchup) {
        await _setMpvProperty('demuxer-max-bytes', '32MiB');
        await _setMpvProperty('demuxer-max-back-bytes', '8MiB');
        await _setMpvProperty('cache-secs', '20');
        await _setMpvProperty('network-timeout', '15');
      } else {
        await _setMpvProperty(
          'demuxer-max-bytes',
          settings.cacheProfile.demuxerMaxBytes,
        );
        await _setMpvProperty(
          'demuxer-max-back-bytes',
          settings.cacheProfile.demuxerMaxBackBytes,
        );
        await _setMpvProperty(
          'cache-secs',
          settings.cacheProfile.cacheSecs.toString(),
        );
        await _setMpvProperty('network-timeout', '15');
      }

      if (settings.autoReconnect) {
        await _setMpvProperty(
          'stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_delay_max=3',
        );
      } else {
        await _setMpvProperty('stream-lavf-o', '');
      }
      _appliedSettingsSig = sig;
    }

    if (!_volumeInitialized) {
      _volumeInitialized = true;
      await _player.setVolume(settings.defaultVolume.clamp(0.0, 100.0));
    }
  }

  void _scheduleMetadataRefresh(String url) {
    _metaTimerFast?.cancel();
    _metaTimerLate?.cancel();
    _metaTimerFast = Timer(const Duration(milliseconds: 900), () {
      if (!_disposed && _activeUrl == url) {
        unawaited(_refreshDecoderMetadata());
      }
    });
    _metaTimerLate = Timer(const Duration(milliseconds: 2500), () {
      if (!_disposed && _activeUrl == url) {
        unawaited(_refreshDecoderMetadata());
      }
    });
  }

  @override
  Future<void> openStream({
    required String url,
    Map<String, String> headers = const {},
    required PlaybackMode mode,
    required AppSettings settings,
  }) async {
    final gen = ++_streamGeneration;
    _isOpeningStream = true;
    _inPlayerOpen = false;
    _pendingOpenError = null;
    _activeUrl = url;
    _metaTimerFast?.cancel();
    _metaTimerLate?.cancel();
    _emit(
      _state.copyWith(
        isBuffering: true,
        errorMessage: '',
        position: Duration.zero,
        duration: Duration.zero,
        diagnostics: PlaybackDiagnostics(activeUrl: url),
      ),
    );
    try {
      await applySettings(settings, mode: mode);
      if (gen != _streamGeneration || _disposed) return;
      if (_currentDeinterlaceMode == DeinterlaceMode.auto &&
          _supportsDeinterlaceAuto == false) {
        await _applyDeinterlace(isInterlacedFrame: false);
      }
      _inPlayerOpen = true;
      await _player.open(
        Media(
          url,
          httpHeaders: headers.isEmpty ? null : headers,
        ),
        play: true,
      );
      if (gen != _streamGeneration || _disposed) return;
      _scheduleMetadataRefresh(url);
    } finally {
      if (gen == _streamGeneration) {
        _isOpeningStream = false;
        _inPlayerOpen = false;
        final pending = _pendingOpenError;
        _pendingOpenError = null;
        if (pending != null) {
          Future<void>.microtask(() {
            if (_disposed ||
                gen != _streamGeneration ||
                _activeUrl != url ||
                _state.errorMessage.isNotEmpty) {
              return;
            }
            _emit(
              _state.copyWith(
                isBuffering: false,
                errorMessage: pending,
                diagnostics: PlaybackDiagnostics(
                  videoCodec: _state.diagnostics.videoCodec,
                  audioCodec: _state.diagnostics.audioCodec,
                  width: _state.diagnostics.width,
                  height: _state.diagnostics.height,
                  fps: _state.diagnostics.fps,
                  hwdecCurrent: _state.diagnostics.hwdecCurrent,
                  bitrateKbps: _state.diagnostics.bitrateKbps,
                  activeUrl: _activeUrl,
                  lastError: pending,
                ),
              ),
            );
          });
        }
      }
    }
  }

  Future<void> _refreshDecoderMetadata() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await _syncDynamicAutoDeinterlace();
      final vcodec = await platform.getProperty('video-codec');
      final acodec = await platform.getProperty('audio-codec');
      final hwdec = await platform.getProperty('hwdec-current');
      final fpsStr = await platform.getProperty('container-fps');
      final bpsStr = await platform.getProperty('video-bitrate');
      _emit(
        _state.copyWith(
          diagnostics: PlaybackDiagnostics(
            videoCodec: vcodec.isNotEmpty ? vcodec : _state.diagnostics.videoCodec,
            audioCodec: acodec.isNotEmpty ? acodec : _state.diagnostics.audioCodec,
            width: _state.diagnostics.width,
            height: _state.diagnostics.height,
            fps: double.tryParse(fpsStr) ?? _state.diagnostics.fps,
            hwdecCurrent: hwdec.isNotEmpty ? hwdec : _state.diagnostics.hwdecCurrent,
            bitrateKbps: (double.tryParse(bpsStr) ?? 0) > 0
                ? (double.tryParse(bpsStr) ?? 0) / 1000.0
                : _state.diagnostics.bitrateKbps,
            activeUrl: _activeUrl,
            lastError: _state.diagnostics.lastError,
          ),
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> togglePlayPause() => _player.playOrPause();

  @override
  Future<void> stop() async {
    _metaTimerFast?.cancel();
    _metaTimerLate?.cancel();
    await _player.stop();
    _emit(_state.copyWith(isPlaying: false, isBuffering: false));
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 100.0));

  @override
  Future<void> setAudioTrack(String trackId) async {
    final target = _player.state.tracks.audio.firstWhere(
      (t) => t.id == trackId,
      orElse: () => AudioTrack.auto(),
    );
    await _player.setAudioTrack(target);
  }

  @override
  Widget buildVideoView({
    required AspectRatioMode aspectRatioMode,
  }) {
    final fit = switch (aspectRatioMode) {
      AspectRatioMode.fit => BoxFit.contain,
      AspectRatioMode.fill => BoxFit.cover,
      AspectRatioMode.ratio16x9 => BoxFit.fill,
      AspectRatioMode.ratio4x3 => BoxFit.fill,
    };
    final double? aspectRatio = switch (aspectRatioMode) {
      AspectRatioMode.ratio16x9 => 16 / 9,
      AspectRatioMode.ratio4x3 => 4 / 3,
      _ => null,
    };

    return ColoredBox(
      color: Colors.black,
      child: Video(
        key: _videoWidgetKey,
        controller: _videoController,
        controls: NoVideoControls,
        fit: fit,
        aspectRatio: aspectRatio,
        fill: Colors.black,
        pauseUponEnteringBackgroundMode: false,
        resumeUponEnteringForegroundMode: false,
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _metaTimerFast?.cancel();
    _metaTimerLate?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    await _player.dispose();
    await _controller.close();
  }
}
