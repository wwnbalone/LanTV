import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/channel.dart';
import '../../core/models/epg_program.dart';
import '../../core/models/subscription.dart';
import '../../core/network/config_backup_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/subscription_repository.dart';

/// Root UI state controller coordinating subscriptions, channels, EPG, and settings.
class AppController extends ChangeNotifier {
  AppController({
    required this.db,
    required this.subscriptionRepo,
    required this.settingsRepo,
    required this.playback,
    this.autoDetectPlatformTv = true,
  });

  final AppDatabase db;
  final SubscriptionRepository subscriptionRepo;
  final SettingsRepository settingsRepo;
  final IptvPlaybackController playback;
  final bool autoDetectPlatformTv;

  AppSettings _settings = const AppSettings();
  bool _platformIsTv = false;
  bool _initialized = false;
  bool _isSyncing = false;
  String _syncStatus = '';
  String _errorBanner = '';

  List<Subscription> _subscriptions = [];
  Subscription? _activeSubscription;
  List<String> _groups = [];
  String _selectedGroup = '全部';
  String _searchQuery = '';
  List<Channel> _allChannels = [];
  List<Channel> _filteredChannels = [];
  Map<int, String> _matchedEpgIds = {};
  Map<String, EpgProgram> _currentPrograms = {};

  DateTime _selectedEpgDate = _todayLocal();
  List<EpgProgram> _selectedChannelPrograms = [];
  bool _isLoadingDayEpg = false;
  int _epgProgramCount = 0;

  bool get initialized => _initialized;
  bool get isSyncing => _isSyncing;
  String get syncStatus => _syncStatus;
  String get errorBanner => _errorBanner;
  AppSettings get settings => _settings;
  bool get isTvMode => _settings.tvModeOverride ?? _platformIsTv;

  List<Subscription> get subscriptions => _subscriptions;
  Subscription? get activeSubscription => _activeSubscription;
  List<String> get groups => ['全部', '收藏', ..._groups];
  String get selectedGroup => _selectedGroup;
  String get searchQuery => _searchQuery;
  List<Channel> get allChannels => _allChannels;
  List<Channel> get filteredChannels => _filteredChannels;
  DateTime get selectedEpgDate => _selectedEpgDate;
  List<EpgProgram> get selectedChannelPrograms => _selectedChannelPrograms;
  bool get isLoadingDayEpg => _isLoadingDayEpg;
  int get epgProgramCount => _epgProgramCount;

  /// Generates 8 selectable local days with today and yesterday immediately visible.
  List<DateTime> get epgDayChoices {
    final today = _todayLocal();
    return [
      today,
      for (var d = 1; d <= 6; d++) today.subtract(Duration(days: d)),
      today.add(const Duration(days: 1)),
    ];
  }

  static DateTime _todayLocal() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> initialize() async {
    _settings = settingsRepo.load();
    playback.updateSettings(_settings);
    if (autoDetectPlatformTv) {
      _platformIsTv = await PlatformBridge.isAndroidTv();
    }
    await reloadSubscriptions();
    _initialized = true;
    notifyListeners();

    // Auto-resume last watched channel if available.
    final active = _activeSubscription;
    if (active != null && active.id != null && _allChannels.isNotEmpty) {
      Channel initial = _allChannels.first;
      if (_settings.resumeLastChannel) {
        final lastId = await subscriptionRepo.getLastWatchedChannelId(active.id!);
        if (lastId != null) {
          final hit = _allChannels.where((c) => c.id == lastId);
          if (hit.isNotEmpty) initial = hit.first;
        }
      }
      await playChannel(initial);
    }
  }

  void clearError() {
    _errorBanner = '';
    notifyListeners();
  }

  Future<void> reloadSubscriptions() async {
    _subscriptions = await subscriptionRepo.getAll();
    _activeSubscription = await subscriptionRepo.getActive();
    await _reloadActiveData();
    notifyListeners();
  }

  Future<void> _reloadActiveData() async {
    final active = _activeSubscription;
    if (active == null || active.id == null) {
      _groups = [];
      _allChannels = [];
      _filteredChannels = [];
      _matchedEpgIds = {};
      _currentPrograms = {};
      _selectedChannelPrograms = [];
      _epgProgramCount = 0;
      return;
    }

    final subId = active.id!;
    _groups = await subscriptionRepo.getGroups(subId);
    _allChannels = await subscriptionRepo.getChannels(subId);
    _matchedEpgIds = await subscriptionRepo.getMatchedEpgIds(subId);
    _epgProgramCount = await subscriptionRepo.getEpgCount(subId);
    _currentPrograms = await subscriptionRepo.getCurrentPrograms(
      subId,
      _matchedEpgIds.values,
    );
    _applyChannelFilter();
    await _loadSelectedChannelDayEpg();
  }

  void _applyChannelFilter() {
    final query = _searchQuery.trim().toLowerCase();
    _filteredChannels = _allChannels.where((ch) {
      if (_selectedGroup == '收藏' && !ch.isFavorite) return false;
      if (_selectedGroup != '全部' &&
          _selectedGroup != '收藏' &&
          ch.groupTitle != _selectedGroup) {
        return false;
      }
      if (query.isNotEmpty) {
        final hitName = ch.name.toLowerCase().contains(query);
        final hitTvg = ch.tvgName.toLowerCase().contains(query);
        final hitNo = ch.channelNumber.toString() == query;
        return hitName || hitTvg || hitNo;
      }
      return true;
    }).toList(growable: false);
  }

  void selectGroup(String group) {
    _selectedGroup = group;
    _applyChannelFilter();
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _applyChannelFilter();
    notifyListeners();
  }

  EpgProgram? currentProgramFor(Channel channel) {
    if (channel.id == null) return null;
    final epgId = _matchedEpgIds[channel.id!];
    if (epgId == null) return null;
    return _currentPrograms[epgId];
  }

  String? matchedEpgIdFor(Channel channel) {
    if (channel.id == null) return null;
    return _matchedEpgIds[channel.id!];
  }

  Future<void> selectEpgDate(DateTime day) async {
    _selectedEpgDate = DateTime(day.year, day.month, day.day);
    await _loadSelectedChannelDayEpg();
    notifyListeners();
  }

  Future<void> _loadSelectedChannelDayEpg() async {
    final active = _activeSubscription;
    final current = playback.currentChannel ??
        (_allChannels.isNotEmpty ? _allChannels.first : null);
    if (active == null || active.id == null || current == null || current.id == null) {
      _selectedChannelPrograms = [];
      return;
    }
    final epgId = _matchedEpgIds[current.id!];
    if (epgId == null || epgId.isEmpty) {
      _selectedChannelPrograms = [];
      return;
    }

    _isLoadingDayEpg = true;
    notifyListeners();
    try {
      _selectedChannelPrograms = await subscriptionRepo.getProgramsForDay(
        subscriptionId: active.id!,
        epgChannelId: epgId,
        localDay: _selectedEpgDate,
      );
    } finally {
      _isLoadingDayEpg = false;
    }
  }

  Future<void> playChannel(Channel channel, {int? sourceIndex}) async {
    final active = _activeSubscription;
    if (active == null) return;
    await playback.playLive(
      subscription: active,
      channel: channel,
      sourceIndex: sourceIndex,
    );
    if (active.id != null && channel.id != null) {
      await subscriptionRepo.recordWatch(active.id!, channel.id!);
    }
    if (channel.name.isNotEmpty) {
      unawaited(PlatformBridge.setWindowTitle('LanTV · ${channel.name}'));
    }
    await _loadSelectedChannelDayEpg();
    notifyListeners();
  }

  Future<void> playRelativeChannel(int delta) async {
    final list = _filteredChannels.isNotEmpty ? _filteredChannels : _allChannels;
    if (list.isEmpty) return;
    final currentId = playback.currentChannel?.id;
    final currentIdx = list.indexWhere((c) => c.id == currentId);
    final nextIdx = currentIdx < 0
        ? 0
        : (currentIdx + delta) % list.length;
    final wrapped = nextIdx < 0 ? list.length - 1 : nextIdx;
    await playChannel(list[wrapped]);
  }

  Future<void> playChannelByNumber(int number) async {
    final hit = _allChannels.where((c) => c.channelNumber == number);
    if (hit.isNotEmpty) {
      await playChannel(hit.first);
    }
  }

  Future<void> playCatchupProgram(EpgProgram program) async {
    final active = _activeSubscription;
    final ch = playback.currentChannel;
    if (active == null || ch == null) return;
    await playback.playCatchup(
      subscription: active,
      channel: ch,
      program: program,
    );
    unawaited(
      PlatformBridge.setWindowTitle('LanTV · [回看] ${ch.name} - ${program.title}'),
    );
    notifyListeners();
  }

  Future<void> toggleFavorite(Channel channel) async {
    await subscriptionRepo.toggleFavorite(channel);
    final idx = _allChannels.indexWhere((c) => c.id == channel.id);
    if (idx >= 0) {
      final updated = channel.copyWith(isFavorite: !channel.isFavorite);
      _allChannels[idx] = updated;
      _applyChannelFilter();
      notifyListeners();
    }
  }

  Future<void> switchSourceLine(int sourceIndex) async {
    final ch = playback.currentChannel;
    if (ch?.id != null) {
      await subscriptionRepo.setPreferredSource(ch!.id!, sourceIndex);
    }
    await playback.switchSource(sourceIndex);
    notifyListeners();
  }

  Future<void> loadDemoBeijingUnicom() async {
    _isSyncing = true;
    _syncStatus = '正在载入北京联通演示源与 7 天节目单...';
    _errorBanner = '';
    notifyListeners();
    try {
      final demo = await subscriptionRepo.loadBeijingUnicomDemo();
      _selectedGroup = '全部';
      _searchQuery = '';
      await reloadSubscriptions();
      if (_allChannels.isNotEmpty && demo.id != null) {
        await playChannel(_allChannels.first);
      }
      _syncStatus = '演示源已就绪（${_allChannels.length} 个频道）';
    } catch (e) {
      _errorBanner = '演示源加载失败: $e';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> saveAndSyncSubscription(
    Subscription subscription, {
    bool activate = true,
    bool syncNow = true,
  }) async {
    _isSyncing = true;
    _syncStatus = '正在保存订阅...';
    _errorBanner = '';
    notifyListeners();
    try {
      final savedId = await subscriptionRepo.save(
        subscription.copyWith(isActive: activate),
      );
      if (activate) {
        await subscriptionRepo.setActive(savedId);
      }
      final saved = subscription.copyWith(id: savedId, isActive: activate);
      if (syncNow) {
        _syncStatus = '正在拉取播放列表与流式解析 EPG...';
        notifyListeners();
        await subscriptionRepo.syncSubscription(
          saved,
          epgRetentionDays: _settings.epgRetentionDays,
        );
      }
      await reloadSubscriptions();
      if (activate && _allChannels.isNotEmpty) {
        await playChannel(_allChannels.first);
      }
      _syncStatus = '同步完成';
    } catch (e) {
      _errorBanner = '订阅同步失败: $e';
      rethrow;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> activateSubscription(int subscriptionId) async {
    await subscriptionRepo.setActive(subscriptionId);
    _selectedGroup = '全部';
    _searchQuery = '';
    await reloadSubscriptions();
    if (_allChannels.isNotEmpty) {
      await playChannel(_allChannels.first);
    }
  }

  Future<void> syncActiveSubscription() async {
    final active = _activeSubscription;
    if (active == null) return;
    await saveAndSyncSubscription(active, activate: true, syncNow: true);
  }

  Future<void> deleteSubscription(int subscriptionId) async {
    await subscriptionRepo.delete(subscriptionId);
    await reloadSubscriptions();
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await settingsRepo.save(next);
    playback.updateSettings(next);
    notifyListeners();
  }

  Future<void> clearCurrentEpg() async {
    final active = _activeSubscription;
    if (active?.id == null) return;
    await subscriptionRepo.clearEpg(active!.id!);
    await _reloadActiveData();
    notifyListeners();
  }

  Future<String> exportBackupJson() async {
    final subs = await db.getSubscriptions();
    final favs = <String, List<String>>{};
    for (final s in subs) {
      if (s.id == null) continue;
      final keys = await db.getFavoriteStableKeys(s.id!);
      if (keys.isNotEmpty) favs[s.name] = keys.toList()..sort();
    }
    return ConfigBackupBundle(
      version: 1,
      exportedAtUtc: DateTime.now().toUtc(),
      settings: _settings,
      subscriptions: subs,
      favoritesBySubscriptionName: favs,
    ).toPrettyJson();
  }

  Future<int> importBackupJson(String jsonText) async {
    final bundle = ConfigBackupBundle.fromJson(jsonText);
    await updateSettings(bundle.settings);
    var count = 0;
    for (final sub in bundle.subscriptions) {
      await db.insertSubscription(sub);
      count++;
    }
    await reloadSubscriptions();
    return count;
  }
}
