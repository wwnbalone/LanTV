import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/epg_program.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/models/subscription.dart';
import 'package:lan_iptv_player/core/player/iptv_playback_controller.dart';
import 'package:lan_iptv_player/core/player/player_engine.dart';

class FakePlayerEngine implements PlayerEngine {
  final StreamController<EngineState> _ctrl = StreamController.broadcast();
  EngineState _state = const EngineState();

  final List<String> openedUrls = [];
  final List<PlaybackMode> openedModes = [];
  final List<Duration> nativeSeeks = [];
  int stopCalls = 0;
  Completer<void>? pendingOpen;

  @override
  Stream<EngineState> get stateStream => _ctrl.stream;

  @override
  EngineState get currentState => _state;

  void emitState(EngineState next) {
    _state = next;
    _ctrl.add(next);
  }

  @override
  Future<void> openStream({
    required String url,
    Map<String, String> headers = const {},
    required PlaybackMode mode,
    required AppSettings settings,
  }) async {
    openedUrls.add(url);
    openedModes.add(mode);
    if (pendingOpen != null) {
      await pendingOpen!.future;
    }
  }

  @override
  Future<void> seek(Duration position) async {
    nativeSeeks.add(position);
  }

  @override
  Future<void> applySettings(AppSettings settings, {PlaybackMode mode = PlaybackMode.live}) async {}

  @override
  Widget buildVideoView({required AspectRatioMode aspectRatioMode}) => const SizedBox.shrink();

  @override
  Future<void> dispose() => _ctrl.close();

  @override
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> setAudioTrack(String trackId) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> togglePlayPause() async {}
}

void main() {
  const sub = Subscription(
    id: 1,
    name: '北京联通',
    url: 'http://192.168.1.1:5140/playlist.m3u',
    regionId: 'beijing_unicom',
    relayConfig: RelayConfig(
      relayType: RelayType.rtp2httpd,
      baseUrl: 'http://192.168.1.1:5140',
      timezoneMode: CatchupTimezoneMode.utcPlus8,
    ),
  );

  const channel = Channel(
    id: 10,
    subscriptionId: 1,
    channelNumber: 1,
    name: 'CCTV-1',
    sources: [
      ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.1:8000', label: '主线'),
      ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.11:8000', label: '备线'),
    ],
    catchupMode: 'default',
    catchupSource:
        r'http://iptv.local:8080/rtsp/10.200.1.10/TVOD/1.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}',
  );

  final prog = EpgProgram(
    subscriptionId: 1,
    epgChannelId: 'CCTV1',
    title: '新闻联播',
    startUtc: DateTime.utc(2026, 12, 22, 11, 0, 0), // 19:00 BJT
    endUtc: DateTime.utc(2026, 12, 22, 11, 30, 0), // 19:30 BJT
  );

  test('live play, failover, catchup playseek reload, and return to live', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    await ctrl.playLive(subscription: sub, channel: channel);
    expect(ctrl.mode, PlaybackMode.live);
    expect(engine.openedUrls.last, 'http://192.168.1.1:5140/rtp/239.3.1.1:8000');

    final failedOver = await ctrl.failoverToNextSource();
    expect(failedOver, isTrue);
    expect(ctrl.activeSourceIndex, 1);
    expect(engine.openedUrls.last, 'http://192.168.1.1:5140/rtp/239.3.1.11:8000');

    await ctrl.playCatchup(subscription: sub, channel: channel, program: prog);
    expect(ctrl.mode, PlaybackMode.catchup);
    expect(
      engine.openedUrls.last,
      'http://192.168.1.1:5140/rtsp/10.200.1.10/TVOD/1.smil?playseek=20261222190000-20261222193000',
    );

    // Non-HLS MPEG-TS catchup seek reloads with shifted playseek window
    await ctrl.seekCatchup(const Duration(minutes: 10));
    expect(
      engine.openedUrls.last,
      'http://192.168.1.1:5140/rtsp/10.200.1.10/TVOD/1.smil?playseek=20261222191000-20261222193000',
    );
    expect(ctrl.catchupTimelinePosition, const Duration(minutes: 10));

    await ctrl.returnToLive();
    expect(ctrl.mode, PlaybackMode.live);
    expect(engine.openedUrls.last, 'http://192.168.1.1:5140/rtp/239.3.1.11:8000');
  });

  test('uses native engine seek for seekable HLS catchup streams', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    final hlsChannel = channel.copyWith(
      catchupSource: 'http://192.168.1.1:5140/http/10.0.0.1/index.m3u8?playseek={utc:YmdHMS}-{utcend:YmdHMS}',
    );
    await ctrl.playCatchup(subscription: sub, channel: hlsChannel, program: prog);
    engine.emitState(const EngineState(duration: Duration(minutes: 30)));
    await Future<void>.delayed(Duration.zero);

    await ctrl.seekCatchup(const Duration(minutes: 5));
    expect(engine.nativeSeeks, [const Duration(minutes: 5)]);
  });

  test('auto-failover switches to backup line on error and stops once all lines are tried', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    const liveSub = Subscription(
      id: 2,
      name: 'IPTV Manager',
      url: 'http://192.168.2.1:5000/playlist.m3u',
      regionId: 'beijing_unicom',
      relayConfig: RelayConfig(
        relayType: RelayType.iptvManager,
        baseUrl: 'http://192.168.2.1:5000',
      ),
    );
    const multiCh = Channel(
      id: 20,
      subscriptionId: 2,
      channelNumber: 1,
      name: 'BRTV北京卫视',
      sources: [
        ChannelSource(
          url: 'http://192.168.2.1:5000/live/111111111111111111111111.ts',
          qualityTag: '4K HDR',
        ),
        ChannelSource(
          url: 'http://192.168.2.1:5000/live/222222222222222222222222.ts',
          qualityTag: '1080P',
        ),
      ],
    );

    await ctrl.playLive(subscription: liveSub, channel: multiCh);
    expect(ctrl.activeSourceIndex, 0);

    // First error -> auto-switches to 1080P backup line
    engine.emitState(const EngineState(errorMessage: '502 Bad Gateway'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeSourceIndex, 1);
    expect(ctrl.statusNotice, contains('已自动切换至 1080P'));
    expect(engine.openedUrls.length, 2);

    // Second error -> all lines tried, stops without infinite loop
    engine.emitState(const EngineState(errorMessage: '504 Gateway Timeout'));
    await Future<void>.delayed(Duration.zero);
    expect(engine.openedUrls.length, 2);
  });

  test('non-fatal decoder errors do not trigger auto-failover', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    const multiCh = Channel(
      id: 21,
      subscriptionId: 1,
      channelNumber: 2,
      name: 'CCTV-4K',
      sources: [
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.21:8000', qualityTag: '4K HDR'),
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.22:8000', qualityTag: '1080P'),
      ],
    );

    await ctrl.playLive(subscription: sub, channel: multiCh);
    expect(engine.openedUrls.length, 1);

    for (final msg in const [
      'Error while decoding frame',
      'Invalid data found when processing input',
      'Hardware decoding failed, falling back',
      'Invalid parameter for deinterlace flag: auto',
    ]) {
      engine.emitState(EngineState(errorMessage: msg));
      await Future<void>.delayed(Duration.zero);
    }

    expect(ctrl.activeSourceIndex, 0);
    expect(engine.openedUrls.length, 1);
  });

  test('errors emitted while openStream is in progress do not trigger auto-failover', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    const multiCh = Channel(
      id: 22,
      subscriptionId: 1,
      channelNumber: 3,
      name: 'CCTV-5',
      sources: [
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.23:8000', qualityTag: '4K'),
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.24:8000', qualityTag: '1080P'),
      ],
    );

    engine.pendingOpen = Completer<void>();
    final playFuture = ctrl.playLive(subscription: sub, channel: multiCh);
    await Future<void>.delayed(Duration.zero);

    // Emit error while old stream teardown / openStream is still pending.
    engine.emitState(const EngineState(errorMessage: '502 Bad Gateway'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeSourceIndex, 0);
    expect(engine.openedUrls.length, 1);

    engine.pendingOpen!.complete();
    await playFuture;
    expect(ctrl.activeSourceIndex, 0);
    expect(engine.openedUrls.length, 1);
  });

  test('non-network error while already playing decoded frames does not trigger failover', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    const multiCh = Channel(
      id: 23,
      subscriptionId: 1,
      channelNumber: 4,
      name: 'CCTV-6',
      sources: [
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.25:8000', qualityTag: '4K'),
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.26:8000', qualityTag: '1080P'),
      ],
    );

    await ctrl.playLive(subscription: sub, channel: multiCh);
    engine.emitState(
      const EngineState(
        isPlaying: true,
        isBuffering: false,
        diagnostics: PlaybackDiagnostics(width: 1920, height: 1080),
        errorMessage: 'some transient internal warning',
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(ctrl.activeSourceIndex, 0);
    expect(engine.openedUrls.length, 1);
  });

  test('failover cooldown prevents instantaneous cascade across 3+ sources', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(
      engine: engine,
      enableWakelock: false,
      failoverCooldown: const Duration(milliseconds: 250),
    );
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    const multiCh = Channel(
      id: 24,
      subscriptionId: 1,
      channelNumber: 5,
      name: 'BRTV',
      sources: [
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.31:8000', qualityTag: '4K HDR'),
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.32:8000', qualityTag: '4K SDR'),
        ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.33:8000', qualityTag: '1080P'),
      ],
    );

    await ctrl.playLive(subscription: sub, channel: multiCh);
    expect(ctrl.activeSourceIndex, 0);

    // First fatal error triggers immediate failover to index 1.
    engine.emitState(const EngineState(errorMessage: '502 Bad Gateway'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeSourceIndex, 1);
    expect(engine.openedUrls.length, 2);

    // Immediate second fatal error is delayed by cooldown (no instant cascade).
    engine.emitState(const EngineState(errorMessage: '503 Service Unavailable'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(ctrl.activeSourceIndex, 1);
    expect(engine.openedUrls.length, 2);

    // After cooldown expires, second failover runs.
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(ctrl.activeSourceIndex, 2);
    expect(engine.openedUrls.length, 3);
  });

  test('clearCurrentChannel stops engine and clears active selection', () async {
    final engine = FakePlayerEngine();
    final ctrl = IptvPlaybackController(engine: engine, enableWakelock: false);
    addTearDown(() async {
      ctrl.dispose();
      await engine.dispose();
    });

    await ctrl.playLive(subscription: sub, channel: channel);
    expect(ctrl.currentChannel, isNotNull);
    expect(ctrl.activeResolvedUrl, isNotEmpty);

    await ctrl.clearCurrentChannel();
    expect(ctrl.currentChannel, isNull);
    expect(ctrl.subscription, isNull);
    expect(ctrl.activeResolvedUrl, isEmpty);
    expect(engine.stopCalls, 1);
  });
}
