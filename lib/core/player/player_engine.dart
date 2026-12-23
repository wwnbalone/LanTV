import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/app_settings.dart';
import '../models/playback_state.dart';

/// Immutable snapshot of underlying media player state.
class EngineState {
  const EngineState({
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 100.0,
    this.audioTracks = const [],
    this.selectedAudioTrackId = 'auto',
    this.diagnostics = const PlaybackDiagnostics(),
    this.errorMessage = '',
  });

  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final double volume;
  final List<AudioTrackInfo> audioTracks;
  final String selectedAudioTrackId;
  final PlaybackDiagnostics diagnostics;
  final String errorMessage;

  EngineState copyWith({
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    double? volume,
    List<AudioTrackInfo>? audioTracks,
    String? selectedAudioTrackId,
    PlaybackDiagnostics? diagnostics,
    String? errorMessage,
  }) {
    return EngineState(
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      audioTracks: audioTracks ?? this.audioTracks,
      selectedAudioTrackId: selectedAudioTrackId ?? this.selectedAudioTrackId,
      diagnostics: diagnostics ?? this.diagnostics,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Abstract playback engine allowing unit/widget tests to swap out libmpv.
abstract class PlayerEngine {
  Stream<EngineState> get stateStream;
  EngineState get currentState;

  Future<void> openStream({
    required String url,
    Map<String, String> headers = const {},
    required PlaybackMode mode,
    required AppSettings settings,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> togglePlayPause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setAudioTrack(String trackId);
  Future<void> applySettings(AppSettings settings, {PlaybackMode mode = PlaybackMode.live});

  /// Builds the video surface widget for this engine.
  Widget buildVideoView({
    required AspectRatioMode aspectRatioMode,
  });

  Future<void> dispose();
}
