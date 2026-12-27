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

  @override
  Stream<EngineState> get stateStream => _controller.stream;

  @override
  EngineState get currentState => _state;

  void _emit(EngineState next) {
    if (_disposed) return;
    _state = next;
    _controller.add(next);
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
      _emit(_state.copyWith(position: pos));
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      _emit(_state.copyWith(duration: dur));
    }));
    _subs.add(_player.stream.volume.listen((vol) {
      _emit(_state.copyWith(volume: vol));
    }));
    // Use structured logs instead of stream.error so non-fatal vd/ad decoder
    // messages (mid-GOP join, hwdec fallback, audio resync) and old-stream
    // teardown logs during openStream() never trigger false auto-failovers.
    _subs.add(_player.stream.log.listen((log) {
      final level = log.level.trim();
      if (level != 'error' && level != 'fatal') return;
      final text = log.text.trim();
      if (text.isEmpty) return;
      final prefix = log.prefix.trim();
      final isFatalPrefix = prefix == 'file' ||
          prefix == 'stream' ||
          prefix == 'cplayer' ||
          (prefix == 'ffmpeg' && _isFatalFfmpegError(text));
      if (!isFatalPrefix) return;
      if (_isOpeningStream) {
        if (_inPlayerOpen) {
          final lower = text.toLowerCase();
          final matchesActive = (_activeUrl.isNotEmpty && text.contains(_activeUrl)) ||
              lower.contains('failed to open') ||
              lower.contains('http error') ||
              lower.contains('server returned');
          if (matchesActive) {
            _pendingOpenError = text;
          }
        }
        return;
      }
      _emit(
        _state.copyWith(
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
      _emit(
        _state.copyWith(
          diagnostics: PlaybackDiagnostics(
            videoCodec: _state.diagnostics.videoCodec,
            audioCodec: _state.diagnostics.audioCodec,
            width: vp.w ?? _state.diagnostics.width,
            height: vp.h ?? _state.diagnostics.height,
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

    final sig =
        '${mode.name}|${settings.hwdecMode.name}|${settings.deinterlaceMode.name}|${settings.cacheProfile.name}|${settings.autoReconnect}';
    if (sig != _appliedSettingsSig) {
      await _setMpvProperty('hwdec', settings.hwdecMode.mpvValue);
      await _setMpvProperty('deinterlace', settings.deinterlaceMode.name);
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
  Future<void> stop() => _player.stop();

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
