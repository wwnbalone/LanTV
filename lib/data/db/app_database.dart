import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/models/channel.dart';
import '../../core/models/epg_program.dart';
import '../../core/models/subscription.dart';

/// SQLite persistence layer using `sqflite_common_ffi` (works identically on
/// Windows, Android via sqlite3 3.9 build hooks, and unit tests).
///
/// Configured with WAL mode and a ~4MB page cache cap for low memory usage.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;
  static bool _ffiInitialized = false;

  static void _ensureFfiInit() {
    if (!_ffiInitialized) {
      sqfliteFfiInit();
      _ffiInitialized = true;
    }
  }

  /// Opens the persistent on-disk database inside the app support directory.
  static Future<AppDatabase> open({String? customPath}) async {
    _ensureFfiInit();
    String dbPath;
    if (customPath != null) {
      dbPath = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      await Directory(dir.path).create(recursive: true);
      dbPath = p.join(dir.path, 'lantv.db');
    }

    final db = await databaseFactoryFfiWal.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
      ),
    );
    return AppDatabase._(db);
  }

  /// Opens an isolated in-memory database for unit/widget tests.
  static Future<AppDatabase> openInMemory() async {
    _ensureFfiInit();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onConfigure: _onConfigureInMemory,
        onCreate: _onCreate,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
    await db.execute('PRAGMA synchronous = NORMAL;');
    await db.execute('PRAGMA cache_size = -4000;');
    await db.execute('PRAGMA temp_store = MEMORY;');
  }

  static Future<void> _onConfigureInMemory(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
    await db.execute('PRAGMA cache_size = -4000;');
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE subscriptions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        url TEXT NOT NULL,
        epg_url TEXT NOT NULL DEFAULT '',
        region_id TEXT NOT NULL DEFAULT 'beijing_unicom',
        relay_config_json TEXT NOT NULL DEFAULT '{}',
        user_agent TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 0,
        is_demo INTEGER NOT NULL DEFAULT 0,
        last_synced_at INTEGER,
        channel_count INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE channels (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subscription_id INTEGER NOT NULL,
        channel_number INTEGER NOT NULL,
        name TEXT NOT NULL,
        group_title TEXT NOT NULL,
        tvg_id TEXT NOT NULL DEFAULT '',
        tvg_name TEXT NOT NULL DEFAULT '',
        logo_url TEXT NOT NULL DEFAULT '',
        sources_json TEXT NOT NULL DEFAULT '[]',
        catchup_mode TEXT NOT NULL DEFAULT '',
        catchup_source TEXT NOT NULL DEFAULT '',
        catchup_days INTEGER NOT NULL DEFAULT 7,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        preferred_source_index INTEGER NOT NULL DEFAULT 0,
        stable_key TEXT NOT NULL DEFAULT '',
        matched_epg_id TEXT,
        FOREIGN KEY (subscription_id) REFERENCES subscriptions(id) ON DELETE CASCADE
      );
    ''');
    await db.execute(
      'CREATE INDEX idx_channels_sub_group ON channels(subscription_id, group_title, sort_order);',
    );
    await db.execute(
      'CREATE INDEX idx_channels_sub_fav ON channels(subscription_id, is_favorite);',
    );

    await db.execute('''
      CREATE TABLE epg_channels (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subscription_id INTEGER NOT NULL,
        epg_id TEXT NOT NULL,
        display_names_json TEXT NOT NULL DEFAULT '[]',
        icon_url TEXT NOT NULL DEFAULT '',
        UNIQUE(subscription_id, epg_id),
        FOREIGN KEY (subscription_id) REFERENCES subscriptions(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE epg_programs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subscription_id INTEGER NOT NULL,
        epg_channel_id TEXT NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        start_ms INTEGER NOT NULL,
        end_ms INTEGER NOT NULL,
        FOREIGN KEY (subscription_id) REFERENCES subscriptions(id) ON DELETE CASCADE
      );
    ''');
    await db.execute(
      'CREATE INDEX idx_epg_prog_lookup ON epg_programs(subscription_id, epg_channel_id, start_ms, end_ms);',
    );

    await db.execute('''
      CREATE TABLE watch_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subscription_id INTEGER NOT NULL,
        channel_id INTEGER NOT NULL,
        played_at INTEGER NOT NULL,
        UNIQUE(subscription_id, channel_id),
        FOREIGN KEY (subscription_id) REFERENCES subscriptions(id) ON DELETE CASCADE,
        FOREIGN KEY (channel_id) REFERENCES channels(id) ON DELETE CASCADE
      );
    ''');
  }

  Future<void> close() => _db.close();

  // ---- Subscriptions ----

  Future<List<Subscription>> getSubscriptions() async {
    final rows = await _db.query('subscriptions', orderBy: 'id ASC');
    return rows.map(Subscription.fromDbMap).toList();
  }

  Future<Subscription?> getActiveSubscription() async {
    final rows = await _db.query(
      'subscriptions',
      where: 'is_active = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return Subscription.fromDbMap(rows.first);
    final all = await _db.query('subscriptions', orderBy: 'id ASC', limit: 1);
    return all.isEmpty ? null : Subscription.fromDbMap(all.first);
  }

  Future<int> insertSubscription(Subscription sub) async {
    return _db.transaction((txn) async {
      if (sub.isActive) {
        await txn.update('subscriptions', {'is_active': 0});
      }
      return txn.insert('subscriptions', sub.toDbMap());
    });
  }

  Future<void> updateSubscription(Subscription sub) async {
    if (sub.id == null) return;
    await _db.transaction((txn) async {
      if (sub.isActive) {
        await txn.update('subscriptions', {'is_active': 0});
      }
      await txn.update(
        'subscriptions',
        sub.toDbMap(),
        where: 'id = ?',
        whereArgs: [sub.id],
      );
    });
  }

  Future<void> setActiveSubscription(int id) async {
    await _db.transaction((txn) async {
      await txn.update('subscriptions', {'is_active': 0});
      await txn.update(
        'subscriptions',
        {'is_active': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> deleteSubscription(int id) async {
    await _db.delete('subscriptions', where: 'id = ?', whereArgs: [id]);
  }

  // ---- Channels ----

  /// Replaces all channels of [subscriptionId] while preserving favorites and
  /// preferred source indices via `stable_key`.
  Future<void> replaceChannels({
    required int subscriptionId,
    required List<Channel> channels,
    String? detectedEpgUrl,
    String? detectedUserAgent,
  }) async {
    await _db.transaction((txn) async {
      final prevRows = await txn.query(
        'channels',
        columns: [
          'name',
          'group_title',
          'stable_key',
          'is_favorite',
          'preferred_source_index',
        ],
        where: 'subscription_id = ?',
        whereArgs: [subscriptionId],
      );
      final savedFavs = <String, bool>{};
      final savedFavsByName = <String, bool>{};
      final savedSourceIdx = <String, int>{};
      final savedSourceIdxByName = <String, int>{};
      for (final row in prevRows) {
        final key = (row['stable_key'] as String?) ?? '';
        final name = (row['name'] as String?) ?? '';
        final groupTitle = (row['group_title'] as String?) ?? '';
        final nameKey = 'name:$groupTitle|$name';
        final isFav = (row['is_favorite'] as int?) == 1;
        final idx = (row['preferred_source_index'] as int?) ?? 0;
        if (key.isNotEmpty) {
          if (isFav) savedFavs[key] = true;
          if (idx > 0) savedSourceIdx[key] = idx;
        }
        if (name.isNotEmpty) {
          if (isFav) savedFavsByName[nameKey] = true;
          if (idx > 0) savedSourceIdxByName[nameKey] = idx;
        }
      }

      await txn.delete(
        'channels',
        where: 'subscription_id = ?',
        whereArgs: [subscriptionId],
      );

      final batch = txn.batch();
      for (final ch in channels) {
        final nameKey = 'name:${ch.groupTitle}|${ch.name}';
        final normalized = ch.copyWith(
          subscriptionId: subscriptionId,
          isFavorite: ch.isFavorite ||
              (savedFavs[ch.stableKey] ?? savedFavsByName[nameKey] ?? false),
          preferredSourceIndex: savedSourceIdx[ch.stableKey] ??
              savedSourceIdxByName[nameKey] ??
              ch.preferredSourceIndex,
        );
        batch.insert('channels', normalized.toDbMap());
      }
      await batch.commit(noResult: true);

      final updateMap = <String, Object?>{
        'channel_count': channels.length,
        'last_synced_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      };
      if (detectedEpgUrl != null && detectedEpgUrl.isNotEmpty) {
        updateMap['epg_url'] = detectedEpgUrl;
      }
      if (detectedUserAgent != null && detectedUserAgent.isNotEmpty) {
        updateMap['user_agent'] = detectedUserAgent;
      }
      await txn.update(
        'subscriptions',
        updateMap,
        where: 'id = ?',
        whereArgs: [subscriptionId],
      );
    });
  }

  Future<List<Channel>> getChannels(
    int subscriptionId, {
    String? groupTitle,
    bool favoritesOnly = false,
    String? query,
  }) async {
    final whereParts = <String>['subscription_id = ?'];
    final args = <Object?>[subscriptionId];

    if (favoritesOnly) {
      whereParts.add('is_favorite = 1');
    } else if (groupTitle != null && groupTitle.isNotEmpty && groupTitle != '全部') {
      whereParts.add('group_title = ?');
      args.add(groupTitle);
    }
    if (query != null && query.trim().isNotEmpty) {
      whereParts.add('(name LIKE ? OR tvg_name LIKE ?)');
      final q = '%${query.trim()}%';
      args
        ..add(q)
        ..add(q);
    }

    final rows = await _db.query(
      'channels',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'sort_order ASC, channel_number ASC',
    );
    return rows.map(Channel.fromDbMap).toList();
  }

  Future<List<String>> getGroups(int subscriptionId) async {
    final rows = await _db.rawQuery(
      'SELECT group_title, MIN(sort_order) AS ord FROM channels '
      'WHERE subscription_id = ? GROUP BY group_title ORDER BY ord ASC',
      [subscriptionId],
    );
    return rows.map((r) => r['group_title'] as String).toList();
  }

  Future<void> setChannelFavorite(int channelId, bool isFavorite) async {
    await _db.update(
      'channels',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  Future<void> setPreferredSourceIndex(int channelId, int sourceIndex) async {
    await _db.update(
      'channels',
      {'preferred_source_index': sourceIndex},
      where: 'id = ?',
      whereArgs: [channelId],
    );
  }

  Future<Set<String>> getFavoriteStableKeys(int subscriptionId) async {
    final rows = await _db.query(
      'channels',
      columns: ['stable_key'],
      where: 'subscription_id = ? AND is_favorite = 1',
      whereArgs: [subscriptionId],
    );
    return rows.map((r) => r['stable_key'] as String).toSet();
  }

  Future<void> updateChannelEpgMatches(
    int subscriptionId,
    Map<int, String> channelIdToEpgId,
  ) async {
    await _db.transaction((txn) async {
      await txn.update(
        'channels',
        {'matched_epg_id': null},
        where: 'subscription_id = ?',
        whereArgs: [subscriptionId],
      );
      final batch = txn.batch();
      for (final entry in channelIdToEpgId.entries) {
        batch.update(
          'channels',
          {'matched_epg_id': entry.value},
          where: 'id = ?',
          whereArgs: [entry.key],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Map<int, String>> getMatchedEpgIds(int subscriptionId) async {
    final rows = await _db.query(
      'channels',
      columns: ['id', 'matched_epg_id'],
      where: 'subscription_id = ? AND matched_epg_id IS NOT NULL',
      whereArgs: [subscriptionId],
    );
    final result = <int, String>{};
    for (final row in rows) {
      final id = row['id'] as int?;
      final epgId = row['matched_epg_id'] as String?;
      if (id != null && epgId != null && epgId.isNotEmpty) {
        result[id] = epgId;
      }
    }
    return result;
  }

  // ---- EPG ----

  Future<void> clearEpgForSubscription(int subscriptionId) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'epg_programs',
        where: 'subscription_id = ?',
        whereArgs: [subscriptionId],
      );
      await txn.delete(
        'epg_channels',
        where: 'subscription_id = ?',
        whereArgs: [subscriptionId],
      );
    });
  }

  Future<void> insertEpgChannelsBatch(
    int subscriptionId,
    List<EpgChannel> channels,
  ) async {
    if (channels.isEmpty) return;
    final batch = _db.batch();
    for (final ch in channels) {
      batch.insert(
        'epg_channels',
        {
          'subscription_id': subscriptionId,
          'epg_id': ch.epgId,
          'display_names_json': jsonEncode(ch.displayNames),
          'icon_url': ch.iconUrl,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> insertEpgProgramsBatch(List<EpgProgram> programs) async {
    if (programs.isEmpty) return;
    final batch = _db.batch();
    for (final prog in programs) {
      batch.insert('epg_programs', prog.toDbMap());
    }
    await batch.commit(noResult: true);
  }

  Future<List<EpgChannel>> getEpgChannels(int subscriptionId) async {
    final rows = await _db.query(
      'epg_channels',
      where: 'subscription_id = ?',
      whereArgs: [subscriptionId],
    );
    return rows.map((row) {
      final rawNames = (row['display_names_json'] as String?) ?? '[]';
      final decoded = jsonDecode(rawNames);
      return EpgChannel(
        epgId: (row['epg_id'] as String?) ?? '',
        displayNames: decoded is List
            ? decoded.map((e) => e.toString()).toList(growable: false)
            : const [],
        iconUrl: (row['icon_url'] as String?) ?? '',
      );
    }).toList();
  }

  Future<void> pruneExpiredEpg({
    int? subscriptionId,
    int retentionDays = 8,
    DateTime? nowUtc,
  }) async {
    final cutoffMs = (nowUtc ?? DateTime.now())
        .toUtc()
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    if (subscriptionId != null) {
      await _db.delete(
        'epg_programs',
        where: 'subscription_id = ? AND end_ms < ?',
        whereArgs: [subscriptionId, cutoffMs],
      );
    } else {
      await _db.delete(
        'epg_programs',
        where: 'end_ms < ?',
        whereArgs: [cutoffMs],
      );
    }
  }

  /// Queries programs for a single matched EPG channel overlapping `[rangeStartUtc, rangeEndUtc)`.
  Future<List<EpgProgram>> getProgramsForRange({
    required int subscriptionId,
    required String epgChannelId,
    required DateTime rangeStartUtc,
    required DateTime rangeEndUtc,
  }) async {
    final rows = await _db.query(
      'epg_programs',
      where:
          'subscription_id = ? AND epg_channel_id = ? AND end_ms > ? AND start_ms < ?',
      whereArgs: [
        subscriptionId,
        epgChannelId,
        rangeStartUtc.toUtc().millisecondsSinceEpoch,
        rangeEndUtc.toUtc().millisecondsSinceEpoch,
      ],
      orderBy: 'start_ms ASC',
    );
    return rows.map(EpgProgram.fromDbMap).toList();
  }

  /// Returns non-empty `epg_id -> icon_url` pairs from `epg_channels`.
  Future<Map<String, String>> getEpgChannelIcons(int subscriptionId) async {
    final rows = await _db.query(
      'epg_channels',
      columns: ['epg_id', 'icon_url'],
      where: "subscription_id = ? AND icon_url != ''",
      whereArgs: [subscriptionId],
    );
    final result = <String, String>{};
    for (final row in rows) {
      final id = (row['epg_id'] as String?) ?? '';
      final icon = (row['icon_url'] as String?) ?? '';
      if (id.isNotEmpty && icon.isNotEmpty) {
        result[id] = icon;
      }
    }
    return result;
  }

  /// Batch-fetches the currently airing program for each channel in [epgChannelIds].
  Future<Map<String, EpgProgram>> getCurrentPrograms({
    required int subscriptionId,
    required Iterable<String> epgChannelIds,
    DateTime? nowUtc,
  }) async {
    final ids = epgChannelIds.where((e) => e.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return {};
    final nowMs = (nowUtc ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final result = <String, EpgProgram>{};
    const chunkSize = 400;
    for (var i = 0; i < ids.length; i += chunkSize) {
      final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
      final chunk = ids.sublist(i, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT * FROM epg_programs '
        'WHERE subscription_id = ? AND epg_channel_id IN ($placeholders) '
        'AND start_ms <= ? AND end_ms > ? '
        'ORDER BY start_ms ASC',
        [subscriptionId, ...chunk, nowMs, nowMs],
      );
      for (final row in rows) {
        final prog = EpgProgram.fromDbMap(row);
        result[prog.epgChannelId] = prog;
      }
    }
    return result;
  }

  Future<int> getEpgProgramCount(int subscriptionId) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM epg_programs WHERE subscription_id = ?',
      [subscriptionId],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  // ---- Watch history ----

  Future<void> recordWatchHistory(int subscriptionId, int channelId) async {
    await _db.insert(
      'watch_history',
      {
        'subscription_id': subscriptionId,
        'channel_id': channelId,
        'played_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int?> getLastWatchedChannelId(int subscriptionId) async {
    final rows = await _db.query(
      'watch_history',
      columns: ['channel_id'],
      where: 'subscription_id = ?',
      whereArgs: [subscriptionId],
      orderBy: 'played_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['channel_id'] as int?;
  }

  Future<List<int>> getRecentChannelIds(int subscriptionId, {int limit = 20}) async {
    final rows = await _db.query(
      'watch_history',
      columns: ['channel_id'],
      where: 'subscription_id = ?',
      whereArgs: [subscriptionId],
      orderBy: 'played_at DESC',
      limit: limit,
    );
    return rows.map((r) => r['channel_id'] as int).toList();
  }
}
