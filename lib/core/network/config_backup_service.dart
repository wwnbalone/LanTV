import 'dart:convert';

import '../models/app_settings.dart';
import '../models/subscription.dart';

/// Serializable backup bundle containing subscriptions, relay rules, favorites, and settings.
class ConfigBackupBundle {
  const ConfigBackupBundle({
    required this.version,
    required this.exportedAtUtc,
    required this.settings,
    required this.subscriptions,
    this.favoritesBySubscriptionName = const {},
  });

  final int version;
  final DateTime exportedAtUtc;
  final AppSettings settings;
  final List<Subscription> subscriptions;
  final Map<String, List<String>> favoritesBySubscriptionName;

  String toPrettyJson() {
    final map = {
      'app': 'LanTV',
      'version': version,
      'exportedAt': exportedAtUtc.toUtc().toIso8601String(),
      'settings': settings.toMap(),
      'subscriptions': subscriptions.map((s) => s.toBackupMap()).toList(),
      'favorites': favoritesBySubscriptionName,
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  static ConfigBackupBundle fromJson(String jsonText) {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件格式无效：根节点不是 JSON 对象');
    }
    final rawSettings = decoded['settings'];
    final settings = rawSettings is Map<String, dynamic>
        ? AppSettings.fromMap(rawSettings)
        : const AppSettings();

    final rawSubs = decoded['subscriptions'];
    final subscriptions = <Subscription>[];
    if (rawSubs is List) {
      for (final item in rawSubs) {
        if (item is Map<String, dynamic>) {
          subscriptions.add(Subscription.fromBackupMap(item));
        }
      }
    }

    final favMap = <String, List<String>>{};
    final rawFavs = decoded['favorites'];
    if (rawFavs is Map) {
      for (final entry in rawFavs.entries) {
        if (entry.value is List) {
          favMap[entry.key.toString()] =
              (entry.value as List).map((e) => e.toString()).toList();
        }
      }
    }

    final exportedRaw = decoded['exportedAt'] as String?;
    return ConfigBackupBundle(
      version: (decoded['version'] as int?) ?? 1,
      exportedAtUtc: DateTime.tryParse(exportedRaw ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      settings: settings,
      subscriptions: subscriptions,
      favoritesBySubscriptionName: favMap,
    );
  }
}
