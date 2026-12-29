import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/epg/epg_matcher.dart';
import 'package:lan_iptv_player/core/epg/epg_sync_service.dart';
import 'package:lan_iptv_player/core/epg/streaming_xmltv_parser.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/epg_program.dart';
import 'package:lan_iptv_player/core/models/subscription.dart';
import 'package:lan_iptv_player/core/regions/beijing_unicom_adapter.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';

void main() {
  const sampleXml = '''<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="ch1">
    <display-name>CCTV-1 综合</display-name>
    <icon src="http://img/cctv1.png" />
  </channel>
  <channel id="ch2" />
  <channel id="ch3">
    <display-name>北京卫视</display-name>
  </channel>
  <programme start="20261222120000 +0800" stop="20261222130000 +0800" channel="ch1">
    <title>新闻30分</title>
    <desc>午间新闻</desc>
  </programme>
  <programme start="20261222190000 +0800" stop="20261222193000 +0800" channel="ch1">
    <title/>
    <desc>空标题测试</desc>
  </programme>
  <programme start="20200101000000 +0800" stop="20200101010000 +0800" channel="ch1">
    <title>过期节目</title>
  </programme>
</tv>''';

  group('StreamingXmltvParser & EpgMatcher', () {
    test('parses plain XML and gzipped XMLTV with self-closing tags and window pruning', () async {
      final nowUtc = DateTime.utc(2026, 12, 22, 6, 0, 0);
      final channelsPlain = <EpgChannel>[];
      final programsPlain = <EpgProgram>[];

      final plainSummary = await StreamingXmltvParser.parseStream(
        byteStream: Stream.value(utf8.encode(sampleXml)),
        subscriptionId: 1,
        nowUtc: nowUtc,
        retentionDays: 8,
        onChannelBatch: (b) async => channelsPlain.addAll(b),
        onProgramBatch: (b) async => programsPlain.addAll(b),
      );
      expect(plainSummary.channelCount, 3);
      expect(plainSummary.programCount, 2);
      expect(plainSummary.skippedOutOfWindowCount, 1);
      expect(channelsPlain[0].iconUrl, 'http://img/cctv1.png');
      expect(programsPlain[0].startUtc, DateTime.utc(2026, 12, 22, 4, 0, 0));
      expect(programsPlain[1].title, '未知节目');

      // Gzip auto-detection via magic bytes (isGzipped omitted)
      final gzBytes = gzip.encode(utf8.encode(sampleXml));
      final gzPrograms = <EpgProgram>[];
      final gzSummary = await StreamingXmltvParser.parseStream(
        byteStream: Stream.fromIterable([gzBytes.sublist(0, 1), gzBytes.sublist(1)]),
        subscriptionId: 1,
        nowUtc: nowUtc,
        onChannelBatch: (_) async {},
        onProgramBatch: (b) async => gzPrograms.addAll(b),
      );
      expect(gzSummary.programCount, 2);
      expect(gzPrograms.first.title, '新闻30分');
    });

    test('matches channels in 3 tiers and persists via EpgSyncService', () async {
      final db = await AppDatabase.openInMemory();
      addTearDown(db.close);

      final subId = await db.insertSubscription(
        const Subscription(name: '测试', url: 'http://example.com/a.m3u'),
      );
      await db.replaceChannels(
        subscriptionId: subId,
        channels: const [
          Channel(
            subscriptionId: 0,
            channelNumber: 1,
            name: '中央一台 HD',
            sources: [ChannelSource(url: 'http://192.168.1.1:5140/rtp/239.1.1.1:8000')],
          ),
          Channel(
            subscriptionId: 0,
            channelNumber: 2,
            name: 'BRTV 北京卫视 4K',
            sources: [ChannelSource(url: 'http://192.168.1.1:5140/rtp/239.1.1.2:8000')],
          ),
        ],
      );

      final sync = EpgSyncService(db: db);
      await sync.syncFromByteStream(
        subscriptionId: subId,
        byteStream: Stream.value(utf8.encode(sampleXml)),
        adapter: const BeijingUnicomAdapter(),
        nowUtc: DateTime.utc(2026, 12, 22, 6, 0, 0),
      );

      final matches = await db.getMatchedEpgIds(subId);
      final channels = await db.getChannels(subId);
      expect(matches[channels[0].id], 'ch1');
      expect(matches[channels[1].id], 'ch3');

      final matcher = EpgMatcher(
        adapter: const BeijingUnicomAdapter(),
        epgChannels: const [
          EpgChannel(epgId: 'custom_id', displayNames: ['CCTV-5+ 体育赛事']),
        ],
      );
      expect(
        matcher.match(const Channel(
          subscriptionId: 1,
          channelNumber: 3,
          name: 'CCTV5PLUS',
        )),
        'custom_id',
      );
    });

    test('uses defaultOffset for offset-less XMLTV timestamps', () {
      final parsed = StreamingXmltvParser.parseXmltvDate(
        '20261222120000',
        defaultOffset: const Duration(hours: 8),
      );
      expect(parsed, DateTime.utc(2026, 12, 22, 4, 0, 0));

      final explicitUtc = StreamingXmltvParser.parseXmltvDate(
        '20261222120000 +0000',
        defaultOffset: const Duration(hours: 8),
      );
      expect(explicitUtc, DateTime.utc(2026, 12, 22, 12, 0, 0));
    });

    test('rejects colliding numeric tvg-id when display name contradicts channel name', () {
      const adapter = BeijingUnicomAdapter();
      final matcher = EpgMatcher(
        adapter: adapter,
        epgChannels: const [
          EpgChannel(epgId: '1', displayNames: ['广东体育']),
          EpgChannel(epgId: 'cctv1_real', displayNames: ['CCTV-1综合']),
          EpgChannel(epgId: 'btv_kj', displayNames: ['BTV科教']),
          EpgChannel(epgId: 'btv_ty', displayNames: ['BTV体育']),
          EpgChannel(epgId: 'kaku', displayNames: ['卡酷动画']),
        ],
      );

      // Numeric tvg-id="1" contradicts CCTV-1综合 -> falls back to name match.
      expect(
        matcher.match(const Channel(
          subscriptionId: 1,
          channelNumber: 1,
          name: 'CCTV-1综合',
          tvgId: '1',
        )),
        'cctv1_real',
      );
      expect(
        matcher.match(const Channel(
          subscriptionId: 1,
          channelNumber: 2,
          name: 'BRTV纪实科教',
        )),
        'btv_kj',
      );
      expect(
        matcher.match(const Channel(
          subscriptionId: 1,
          channelNumber: 3,
          name: 'BRTV体育休闲',
        )),
        'btv_ty',
      );
      expect(
        matcher.match(const Channel(
          subscriptionId: 1,
          channelNumber: 4,
          name: 'BRTV卡酷少儿',
        )),
        'kaku',
      );
    });

    test('normalizes CCTV 4K/8K, CCTV-4 Europe/America, CGTN, CETV, and 超高清', () {
      const adapter = BeijingUnicomAdapter();
      expect(adapter.normalizeChannelNameForEpg('CCTV 4K 超高清'), 'CCTV4K');
      expect(adapter.normalizeChannelNameForEpg('CCTV 8K'), 'CCTV8K');
      expect(adapter.normalizeChannelNameForEpg('CCTV-4 中文国际 欧洲'), 'CCTV4欧洲');
      expect(adapter.normalizeChannelNameForEpg('CCTV4EUO'), 'CCTV4欧洲');
      expect(adapter.normalizeChannelNameForEpg('CCTV-4 中文国际 美洲'), 'CCTV4美洲');
      expect(adapter.normalizeChannelNameForEpg('CCTV4AME'), 'CCTV4美洲');
      expect(adapter.normalizeChannelNameForEpg('CGTN 记录'), 'CGTN纪录');
      expect(adapter.normalizeChannelNameForEpg('CGTN 新闻'), 'CGTN');
      expect(adapter.normalizeChannelNameForEpg('中国教育1台'), 'CETV1');
      expect(adapter.normalizeChannelNameForEpg('中国教育一套'), 'CETV1');
      expect(adapter.normalizeChannelNameForEpg('BRTV纪实科教'), 'BTV纪实科教');
      expect(adapter.normalizeChannelNameForEpg('BTV科教'), 'BTV纪实科教');
      expect(adapter.normalizeChannelNameForEpg('北京纪实'), 'BTV纪实科教');
      expect(adapter.normalizeChannelNameForEpg('求索记录'), '求索纪录');
      expect(adapter.normalizeChannelNameForEpg('BRTV体育休闲'), 'BTV体育休闲');
      expect(adapter.normalizeChannelNameForEpg('BTV体育'), 'BTV体育休闲');
      expect(adapter.normalizeChannelNameForEpg('BRTV卡酷少儿'), '卡酷少儿');
      expect(adapter.normalizeChannelNameForEpg('卡酷动画'), '卡酷少儿');
      expect(adapter.normalizeChannelNameForEpg('北京卫视 超高清'), '北京卫视');
    });
  });
}
