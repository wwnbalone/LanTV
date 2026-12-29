import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/epg_program.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/models/subscription.dart';
import 'package:lan_iptv_player/core/network/config_backup_service.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';

void main() {
  group('AppDatabase & ConfigBackupBundle', () {
    test('handles subscription CRUD, preserves favorites on resync, and queries EPG ranges', () async {
      final db = await AppDatabase.openInMemory();
      addTearDown(db.close);

      final subId = await db.insertSubscription(
        const Subscription(
          name: '北京联通',
          url: 'http://192.168.1.1:5140/playlist.m3u',
          isActive: true,
        ),
      );
      await db.replaceChannels(
        subscriptionId: subId,
        channels: const [
          Channel(
            subscriptionId: 0,
            channelNumber: 1,
            name: 'CCTV-1',
            groupTitle: '央视',
            tvgId: 'CCTV1',
            sources: [ChannelSource(url: 'http://a/1'), ChannelSource(url: 'http://a/2')],
          ),
        ],
      );

      var channels = await db.getChannels(subId);
      await db.setChannelFavorite(channels.first.id!, true);
      await db.setPreferredSourceIndex(channels.first.id!, 1);
      await db.recordWatchHistory(subId, channels.first.id!);

      // Re-sync channels with a changed tvgId and verify favorite + preferred source still survive via name fallback
      await db.replaceChannels(
        subscriptionId: subId,
        channels: const [
          Channel(
            subscriptionId: 0,
            channelNumber: 1,
            name: 'CCTV-1',
            groupTitle: '央视',
            tvgId: 'CCTV1_NEW',
            sources: [ChannelSource(url: 'http://a/1'), ChannelSource(url: 'http://a/2')],
          ),
        ],
      );
      channels = await db.getChannels(subId);
      expect(channels.first.isFavorite, isTrue);
      expect(channels.first.preferredSourceIndex, 1);

      final now = DateTime.utc(2026, 12, 22, 6, 0, 0);
      await db.insertEpgProgramsBatch([
        EpgProgram(
          subscriptionId: subId,
          epgChannelId: 'CCTV1',
          title: '正在播放节目',
          startUtc: now.subtract(const Duration(minutes: 30)),
          endUtc: now.add(const Duration(minutes: 30)),
        ),
      ]);
      final currentMap = await db.getCurrentPrograms(
        subscriptionId: subId,
        epgChannelIds: ['CCTV1'],
        nowUtc: now,
      );
      expect(currentMap['CCTV1']?.title, '正在播放节目');

      final rangeList = await db.getProgramsForRange(
        subscriptionId: subId,
        epgChannelId: 'CCTV1',
        rangeStartUtc: now.subtract(const Duration(hours: 2)),
        rangeEndUtc: now.add(const Duration(hours: 2)),
      );
      expect(rangeList.length, 1);
    });

    test('exports and restores ConfigBackupBundle JSON round-trip', () {
      final bundle = ConfigBackupBundle(
        version: 1,
        exportedAtUtc: DateTime.utc(2026, 12, 22, 0, 0, 0),
        settings: const AppSettings(
          hwdecMode: HwdecMode.auto,
          cacheProfile: PlayerCacheProfile.balanced,
          autoPipOnBackground: false,
        ),
        subscriptions: const [
          Subscription(
            name: '北京联通主力',
            url: 'http://192.168.1.1:5140/playlist.m3u',
            relayConfig: RelayConfig(
              baseUrl: 'http://192.168.1.1:5140',
              r2hToken: 'tok',
            ),
            isActive: true,
          ),
        ],
        favoritesBySubscriptionName: const {
          '北京联通主力': ['id:CCTV1|CCTV-1'],
        },
      );

      final restored = ConfigBackupBundle.fromJson(bundle.toPrettyJson());
      expect(restored.version, 1);
      expect(restored.settings.hwdecMode, HwdecMode.auto);
      expect(restored.settings.cacheProfile, PlayerCacheProfile.balanced);
      expect(restored.settings.autoPipOnBackground, isFalse);
      expect(AppSettings.fromMap(const {}).autoPipOnBackground, isTrue);
      expect(restored.subscriptions.single.relayConfig.r2hToken, 'tok');
      expect(restored.favoritesBySubscriptionName['北京联通主力'], ['id:CCTV1|CCTV-1']);
    });
  });
}
