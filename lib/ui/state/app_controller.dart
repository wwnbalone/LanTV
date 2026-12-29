import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

import '../../core/logos/channel_logo_resolver.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/app_version_info.dart';
import '../../core/models/channel.dart';
import '../../core/models/epg_program.dart';
import '../../core/models/subscription.dart';
import '../../core/network/app_update_service.dart';
import '../../core/network/config_backup_service.dart';
import '../../core/network/lan_probe_service.dart';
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
    AppUpdateService? updateService,
    AppVersionInfo? initialAppVersion,
  })  : _updateService = updateService ?? AppUpdateService(),
        _hasInitialAppVersion = initialAppVersion != null,
        _appVersion = initialAppVersion ?? AppVersionInfo.fallback {
    PlatformBridge.setMediaCallbacks(
      onMediaAction: _handleMediaAction,
      onPipDismissed: _handlePipDismissed,
    );
    playback.addListener(_syncMediaNotification);
  }

  final AppDatabase db;
  final SubscriptionRepository subscriptionRepo;
  final SettingsRepository settingsRepo;
  final IptvPlaybackController playback;
  final bool autoDetectPlatformTv;
  final AppUpdateService _updateService;
  final bool _hasInitialAppVersion;

  AppSettings _settings = const AppSettings();
  AppVersionInfo _appVersion;
  Color? _dynamicSeedColor;
  bool _isCheckingUpdate = false;
  AppUpdateCheckResult? _lastUpdateResult;
  Future<AppUpdateCheckResult>? _inFlightUpdateCheck;
  bool _platformIsTv = false;
  bool _initialized = false;
  bool _isSyncing = false;
  bool _isProbingServer = false;
  String _syncStatus = '';
  String _errorBanner = '';
  String _epgWarning = '';
  LanProbeResult? _activeServerStatus;

  List<Subscription> _subscriptions = [];
  Subscription? _activeSubscription;
  List<String> _groups = [];
  String _selectedGroup = '全部';
  String _qualityFilter = 'all';
  String _searchQuery = '';
  List<Channel> _allChannels = [];
  List<Channel> _filteredChannels = [];
  List<Channel> _recentChannels = [];
  Channel? _previousChannel;
  Map<String, int> _groupCounts = {};
  Map<int, String> _matchedEpgIds = {};
  Map<String, String> _epgChannelIcons = {};
  Map<String, EpgProgram> _currentPrograms = {};

  Channel? _guideChannel;
  DateTime _selectedEpgDate = _todayLocal();
  List<EpgProgram> _selectedChannelPrograms = [];
  bool _isLoadingDayEpg = false;
  bool _isSyncingEpg = false;
  DateTime? _lastCurrentProgramsFetchUtc;
  bool _refreshingCurrentPrograms = false;
  int _epgProgramCount = 0;
  String _lastMediaNotificationSig = '';
  bool _disposed = false;

  bool get initialized => _initialized;
  bool get isSyncing => _isSyncing;
  bool get isProbingServer => _isProbingServer;
  String get syncStatus => _syncStatus;
  String get errorBanner => _errorBanner;
  String get epgWarning => _epgWarning;
  LanProbeResult? get activeServerStatus => _activeServerStatus;
  AppSettings get settings => _settings;
  AppVersionInfo get appVersion => _appVersion;
  Color? get dynamicSeedColor => _dynamicSeedColor;
  bool get supportsDynamicColor => _dynamicSeedColor != null;
  bool get isCheckingUpdate => _isCheckingUpdate;
  AppUpdateCheckResult? get lastUpdateResult => _lastUpdateResult;
  bool get isTvMode => _settings.tvModeOverride ?? _platformIsTv;

  List<Subscription> get subscriptions => _subscriptions;
  Subscription? get activeSubscription => _activeSubscription;
  List<String> get groups => [
        '全部',
        '收藏',
        if (_recentChannels.isNotEmpty) '最近',
        ..._groups,
      ];
  String get selectedGroup => _selectedGroup;
  String get qualityFilter => _qualityFilter;
  String get searchQuery => _searchQuery;
  List<Channel> get allChannels => _allChannels;
  List<Channel> get filteredChannels => _filteredChannels;
  List<Channel> get recentChannels => _recentChannels;
  Channel? get previousChannel => _previousChannel;
  Map<String, int> get groupCounts => _groupCounts;
  Channel? get guideChannel => _guideChannel ?? playback.currentChannel ?? (_allChannels.isNotEmpty ? _allChannels.first : null);
  DateTime get selectedEpgDate => _selectedEpgDate;
  List<EpgProgram> get selectedChannelPrograms => _selectedChannelPrograms;
  bool get isLoadingDayEpg => _isLoadingDayEpg;
  bool get isSyncingEpg => _isSyncingEpg;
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

  void _handleMediaAction(String action) {
    if (_disposed) return;
    switch (action) {
      case 'play':
        unawaited(playback.engine.play());
        break;
      case 'pause':
        unawaited(playback.engine.pause());
        break;
      case 'toggle_play_pause':
        unawaited(playback.togglePlayPause());
        break;
      case 'next':
        unawaited(playRelativeChannel(1));
        break;
      case 'previous':
        unawaited(playRelativeChannel(-1));
        break;
      case 'stop':
        unawaited(playback.engine.pause());
        unawaited(PlatformBridge.stopMediaNotification());
        break;
    }
  }

  void _handlePipDismissed() {
    if (_disposed) return;
    unawaited(playback.engine.pause());
  }

  void _syncMediaNotification() {
    if (_disposed || isTvMode) return;
    final ch = playback.currentChannel;
    if (ch == null || playback.isDemoPlayback) {
      if (_lastMediaNotificationSig != 'stopped') {
        _lastMediaNotificationSig = 'stopped';
        unawaited(PlatformBridge.stopMediaNotification());
      }
      return;
    }

    final engine = playback.engineState;
    final quality = playback.activeSource?.displayTag ?? '';
    final epgTitle = currentProgramFor(ch)?.title ?? '';
    final subtitle = epgTitle.isNotEmpty
        ? epgTitle
        : (quality.isNotEmpty ? '直播中 · $quality' : 'LanTV 局域网直播');
    final logoUrl = primaryLogoUrlFor(ch);
    final sig =
        '${ch.id}|${ch.name}|$subtitle|$quality|$logoUrl|${engine.isPlaying}|${engine.isBuffering}';
    if (sig == _lastMediaNotificationSig) return;
    _lastMediaNotificationSig = sig;

    if (engine.isPlaying || engine.isBuffering) {
      unawaited(PlatformBridge.requestNotificationPermissionIfNeeded());
    }
    unawaited(
      PlatformBridge.updateMediaNotification(
        title: ch.name,
        subtitle: subtitle,
        quality: quality,
        logoUrl: logoUrl,
        isPlaying: engine.isPlaying,
        isBuffering: engine.isBuffering,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    playback.removeListener(_syncMediaNotification);
    PlatformBridge.setMediaCallbacks();
    super.dispose();
  }

  Future<void> initialize() async {
    PlatformBridge.ensureCallHandlerInitialized();
    final openedFromNotification =
        await PlatformBridge.consumeNativePendingOpenPlayer();
    final sharedSource =
        await PlatformBridge.consumeNativePendingSharedSource();
    _dynamicSeedColor = await PlatformBridge.getDynamicSeedColor();
    _settings = settingsRepo.load();
    playback.updateSettings(_settings);
    if (autoDetectPlatformTv) {
      _platformIsTv = await PlatformBridge.isAndroidTv();
    }
    if (!_hasInitialAppVersion) {
      _appVersion = await PlatformBridge.getAppVersion();
    }
    await reloadSubscriptions();
    _initialized = true;
    notifyListeners();
    if (sharedSource != null) {
      PlatformBridge.deliverSharedSource(sharedSource);
    }

    // Auto-resume last watched channel if available. Only boot straight into
    // channel 1 automatically on Android TV leanback mode.
    final active = _activeSubscription;
    if (active != null && active.id != null && _allChannels.isNotEmpty) {
      Channel? initial;
      if (_settings.resumeLastChannel || openedFromNotification) {
        final lastId = await subscriptionRepo.getLastWatchedChannelId(active.id!);
        if (lastId != null) {
          final hit = _allChannels.where((c) => c.id == lastId);
          if (hit.isNotEmpty) initial = hit.first;
        }
      }
      if (initial == null && (isTvMode || openedFromNotification)) {
        initial = _allChannels.first;
      }
      if (initial != null) {
        await playChannel(initial);
      }
      if (openedFromNotification && playback.currentChannel != null) {
        PlatformBridge.requestOpenPlayer();
      }
      if (!active.isDemo) {
        unawaited(probeActiveServer());
        if ((_epgProgramCount == 0 || _currentPrograms.isEmpty) &&
            (active.epgUrl.trim().isNotEmpty ||
                _settings.enableBuiltinEpgFallback)) {
          unawaited(refreshEpg().catchError((_) {}));
        }
      }
    }
  }

  void clearError() {
    _errorBanner = '';
    _epgWarning = '';
    notifyListeners();
  }

  /// Manually checks GitHub Releases for a newer version of LanTV.
  /// Never called automatically on app startup.
  Future<AppUpdateCheckResult> checkForUpdate() {
    final existing = _inFlightUpdateCheck;
    if (existing != null) return existing;

    final future = _performUpdateCheck();
    _inFlightUpdateCheck = future;
    return future;
  }

  Future<AppUpdateCheckResult> _performUpdateCheck() async {
    _isCheckingUpdate = true;
    notifyListeners();
    try {
      final result = await _updateService.checkForUpdate(
        currentVersion: _appVersion,
      );
      _lastUpdateResult = result;
      return result;
    } finally {
      _isCheckingUpdate = false;
      _inFlightUpdateCheck = null;
      notifyListeners();
    }
  }

  Future<void> probeActiveServer() async {
    final active = _activeSubscription;
    if (active == null || active.isDemo) {
      _activeServerStatus = null;
      notifyListeners();
      return;
    }
    _isProbingServer = true;
    notifyListeners();
    try {
      _activeServerStatus =
          await subscriptionRepo.probeService.probeRelay(active.relayConfig);
    } finally {
      _isProbingServer = false;
      notifyListeners();
    }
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
      _recentChannels = [];
      _groupCounts = {};
      _matchedEpgIds = {};
      _epgChannelIcons = {};
      _currentPrograms = {};
      _lastCurrentProgramsFetchUtc = null;
      _selectedChannelPrograms = [];
      _guideChannel = null;
      _epgProgramCount = 0;
      return;
    }

    final subId = active.id!;
    _groups = await subscriptionRepo.getGroups(subId);
    _allChannels = await subscriptionRepo.getChannels(subId);
    _matchedEpgIds = await subscriptionRepo.getMatchedEpgIds(subId);
    _epgChannelIcons = await subscriptionRepo.getEpgChannelIcons(subId);
    _epgProgramCount = await subscriptionRepo.getEpgCount(subId);
    _currentPrograms = await subscriptionRepo.getCurrentPrograms(
      subId,
      _matchedEpgIds.values,
    );
    _lastCurrentProgramsFetchUtc = DateTime.now().toUtc();
    final activeCh = playback.currentChannel;
    if (activeCh != null && _allChannels.isNotEmpty) {
      Channel? refreshed;
      if (activeCh.id != null) {
        final byId = _allChannels.where((c) => c.id == activeCh.id);
        if (byId.isNotEmpty) refreshed = byId.first;
      }
      if (refreshed == null) {
        final byKey =
            _allChannels.where((c) => c.stableKey == activeCh.stableKey);
        if (byKey.isNotEmpty) refreshed = byKey.first;
      }
      if (refreshed != null) {
        playback.syncChannelMetadata(refreshed);
      }
    }
    await _reloadRecentChannels(subId);
    _recomputeGroupCounts();
    _applyChannelFilter();
    await _loadSelectedChannelDayEpg();
  }

  Future<void> _reloadRecentChannels(int subId) async {
    final ids = await subscriptionRepo.getRecentChannelIds(subId, limit: 10);
    final byId = {for (final ch in _allChannels) if (ch.id != null) ch.id!: ch};
    _recentChannels = [
      for (final id in ids)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  void _recomputeGroupCounts() {
    final counts = <String, int>{
      '全部': _allChannels.length,
      '收藏': _allChannels.where((c) => c.isFavorite).length,
      '最近': _recentChannels.length,
    };
    for (final ch in _allChannels) {
      counts[ch.groupTitle] = (counts[ch.groupTitle] ?? 0) + 1;
    }
    _groupCounts = counts;
  }

  void _applyChannelFilter() {
    final query = _searchQuery.trim().toLowerCase();
    final sourceList = _selectedGroup == '最近' ? _recentChannels : _allChannels;
    _filteredChannels = sourceList.where((ch) {
      if (_selectedGroup == '收藏' && !ch.isFavorite) return false;
      if (_selectedGroup != '全部' &&
          _selectedGroup != '收藏' &&
          _selectedGroup != '最近' &&
          ch.groupTitle != _selectedGroup) {
        return false;
      }
      if (_qualityFilter == 'uhd' && !ch.isUhd) return false;
      if (_qualityFilter == 'multi' && !ch.hasMultipleQualities) return false;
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

  void setQualityFilter(String filter) {
    _qualityFilter = filter;
    _applyChannelFilter();
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _applyChannelFilter();
    notifyListeners();
  }

  Future<void> selectGuideChannel(Channel channel) async {
    _guideChannel = channel;
    await _loadSelectedChannelDayEpg(targetChannel: channel);
    _syncMediaNotification();
    notifyListeners();
  }

  EpgProgram? currentProgramFor(Channel channel) {
    if (channel.id == null) return null;
    final epgId = _matchedEpgIds[channel.id!];
    if (epgId == null) return null;
    final prog = _currentPrograms[epgId];
    if (prog == null) return null;
    final nowUtc = DateTime.now().toUtc();
    if (prog.statusAt(nowUtc) != ProgramStatus.live) {
      unawaited(refreshCurrentProgramsIfNeeded(force: true));
      return null;
    }
    return prog;
  }

  /// Returns the XMLTV `<icon src>` URL matched to [channel], if any.
  String epgIconFor(Channel channel) {
    if (channel.id == null) return '';
    final epgId = _matchedEpgIds[channel.id!];
    if (epgId == null || epgId.isEmpty) return '';
    return _epgChannelIcons[epgId] ?? '';
  }

  /// Returns the highest-priority resolved logo URL for [channel], or `''`.
  String primaryLogoUrlFor(Channel channel) {
    final candidates = ChannelLogoResolver.resolveCandidates(
      name: channel.name,
      primaryLogoUrl: channel.logoUrl,
      epgIconUrl: epgIconFor(channel),
    );
    return candidates.isNotEmpty ? candidates.first : '';
  }

  /// Re-queries currently airing EPG rows when cached entries expire or age out.
  Future<void> refreshCurrentProgramsIfNeeded({bool force = false}) async {
    if (_disposed || _refreshingCurrentPrograms) return;
    final active = _activeSubscription;
    if (active == null || active.id == null || _matchedEpgIds.isEmpty) return;

    final nowUtc = DateTime.now().toUtc();
    if (!force) {
      final hasExpired = _currentPrograms.values
          .any((p) => !nowUtc.isBefore(p.endUtc));
      final stale = _lastCurrentProgramsFetchUtc == null ||
          nowUtc.difference(_lastCurrentProgramsFetchUtc!) >=
              const Duration(seconds: 55);
      final missing = _currentPrograms.isEmpty && _epgProgramCount > 0;
      if (!hasExpired && !stale && !missing) return;
    }

    _refreshingCurrentPrograms = true;
    try {
      final subId = active.id!;
      final next = await subscriptionRepo.getCurrentPrograms(
        subId,
        _matchedEpgIds.values,
        nowUtc: nowUtc,
      );
      _lastCurrentProgramsFetchUtc = nowUtc;
      final changed = _didProgramsChange(_currentPrograms, next);
      _currentPrograms = next;
      if (changed) {
        _syncMediaNotification();
        if (!_disposed) notifyListeners();
      }
    } finally {
      _refreshingCurrentPrograms = false;
    }
  }

  bool _didProgramsChange(
    Map<String, EpgProgram> prev,
    Map<String, EpgProgram> next,
  ) {
    if (prev.length != next.length) return true;
    for (final entry in next.entries) {
      final old = prev[entry.key];
      if (old == null ||
          old.title != entry.value.title ||
          old.startUtc != entry.value.startUtc ||
          old.endUtc != entry.value.endUtc) {
        return true;
      }
    }
    return false;
  }

  /// Refreshes only the XMLTV EPG for the active subscription.
  Future<void> refreshEpg({bool force = false}) async {
    final active = _activeSubscription;
    if (_disposed || active == null || active.id == null) return;
    if (_isSyncingEpg) return;
    if (!force &&
        !active.isDemo &&
        active.epgUrl.trim().isEmpty &&
        !_settings.enableBuiltinEpgFallback) {
      return;
    }

    final subId = active.id!;
    _isSyncingEpg = true;
    _epgWarning = '';
    notifyListeners();
    try {
      await subscriptionRepo.syncEpgOnly(
        active,
        epgRetentionDays: _settings.epgRetentionDays,
        allowBuiltinEpgFallback: _settings.enableBuiltinEpgFallback,
      );
      _matchedEpgIds = await subscriptionRepo.getMatchedEpgIds(subId);
      _epgChannelIcons = await subscriptionRepo.getEpgChannelIcons(subId);
      _epgProgramCount = await subscriptionRepo.getEpgCount(subId);
      _currentPrograms = await subscriptionRepo.getCurrentPrograms(
        subId,
        _matchedEpgIds.values,
      );
      _lastCurrentProgramsFetchUtc = DateTime.now().toUtc();
      await _loadSelectedChannelDayEpg();
      _syncMediaNotification();
    } catch (e) {
      _epgWarning = '节目单加载失败：$e';
    } finally {
      _isSyncingEpg = false;
      if (!_disposed) notifyListeners();
    }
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

  Future<void> _loadSelectedChannelDayEpg({Channel? targetChannel}) async {
    final active = _activeSubscription;
    final current = targetChannel ??
        _guideChannel ??
        playback.currentChannel ??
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
    final prev = playback.currentChannel;
    if (prev != null && prev.id != channel.id) {
      _previousChannel = prev;
    }
    _guideChannel = channel;
    await playback.playLive(
      subscription: active,
      channel: channel,
      sourceIndex: sourceIndex,
    );
    if (active.id != null && channel.id != null) {
      await subscriptionRepo.recordWatch(active.id!, channel.id!);
      await _reloadRecentChannels(active.id!);
      _recomputeGroupCounts();
      if (_selectedGroup == '最近') _applyChannelFilter();
    }
    if (channel.name.isNotEmpty) {
      unawaited(PlatformBridge.setWindowTitle('LanTV · ${channel.name}'));
    }
    await _loadSelectedChannelDayEpg(targetChannel: channel);
    _syncMediaNotification();
    notifyListeners();
  }

  /// Toggles instantly back to the previously watched channel (`Backspace` / `P`).
  Future<bool> switchToPreviousChannel() async {
    final target = _previousChannel;
    if (target == null) return false;
    await playChannel(target);
    return true;
  }

  Future<void> saveDefaultVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _settings = _settings.copyWith(defaultVolume: clamped);
    await settingsRepo.save(_settings);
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
    final idx = channel.id != null
        ? _allChannels.indexWhere((c) => c.id == channel.id)
        : -1;
    final canonical = idx >= 0 ? _allChannels[idx] : channel;
    final nextFav = !canonical.isFavorite;
    if (canonical.id != null) {
      await subscriptionRepo.setChannelFavorite(canonical.id!, nextFav);
    }
    final updated = canonical.copyWith(isFavorite: nextFav);
    if (idx >= 0) {
      _allChannels[idx] = updated;
    }
    final recentIdx = _recentChannels.indexWhere((c) => c.id == updated.id);
    if (recentIdx >= 0) {
      _recentChannels[recentIdx] = updated;
    }
    if (_previousChannel?.id != null && _previousChannel!.id == updated.id) {
      _previousChannel = updated;
    }
    if (_guideChannel?.id != null && _guideChannel!.id == updated.id) {
      _guideChannel = updated;
    }
    playback.syncChannelMetadata(updated);
    _recomputeGroupCounts();
    _applyChannelFilter();
    notifyListeners();
  }

  /// Ensures [channel] is present in [filteredChannels] when opening a
  /// channel list drawer so the currently playing channel can be scrolled into view.
  void ensureChannelVisibleInFilter(Channel channel) {
    if (_filteredChannels.any((c) => c.id == channel.id)) return;
    _searchQuery = '';
    _qualityFilter = 'all';
    _applyChannelFilter();
    if (!_filteredChannels.any((c) => c.id == channel.id)) {
      _selectedGroup = _groups.contains(channel.groupTitle)
          ? channel.groupTitle
          : '全部';
      _applyChannelFilter();
    }
    notifyListeners();
  }

  Future<void> switchSourceLine(int sourceIndex) async {
    final ch = playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return;
    final safeIdx = sourceIndex.clamp(0, ch.sources.length - 1);
    if (safeIdx == playback.activeSourceIndex &&
        playback.engineState.errorMessage.isEmpty) {
      return;
    }
    if (ch.id != null) {
      final listIdx = _allChannels.indexWhere((c) => c.id == ch.id);
      if (listIdx >= 0) {
        _allChannels[listIdx] =
            _allChannels[listIdx].copyWith(preferredSourceIndex: safeIdx);
        _applyChannelFilter();
      }
      // Persist asynchronously so slow SQLite writes never stall source switching.
      unawaited(subscriptionRepo.setPreferredSource(ch.id!, safeIdx));
    }
    await playback.switchSource(safeIdx);
    notifyListeners();
  }

  Future<void> loadDemoBeijingUnicom({bool autoPlay = true}) async {
    _isSyncing = true;
    _syncStatus = '正在载入北京联通演示源与 7 天节目单...';
    _errorBanner = '';
    notifyListeners();
    try {
      final demo = await subscriptionRepo.loadBeijingUnicomDemo();
      _selectedGroup = '全部';
      _searchQuery = '';
      await reloadSubscriptions();
      if (autoPlay && _allChannels.isNotEmpty && demo.id != null) {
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
    bool autoPlay = false,
  }) async {
    _isSyncing = true;
    _syncStatus = '正在保存订阅...';
    _errorBanner = '';
    _epgWarning = '';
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
        _syncStatus = '正在拉取频道目录与节目单...';
        notifyListeners();
        await subscriptionRepo.syncSubscription(
          saved,
          epgRetentionDays: _settings.epgRetentionDays,
          mergeQualityVariants: _settings.mergeQualityVariants,
          allowBuiltinEpgFallback: _settings.enableBuiltinEpgFallback,
          onEpgWarning: (w) => _epgWarning = w,
        );
      }
      await reloadSubscriptions();
      if (activate) {
        if (autoPlay && _allChannels.isNotEmpty) {
          await playChannel(_allChannels.first);
        } else if (playback.currentChannel != null) {
          final currentId = playback.currentChannel!.id;
          final stillPresent = _allChannels.any((c) => c.id == currentId);
          if (playback.subscription?.id != savedId || !stillPresent) {
            await playback.clearCurrentChannel();
          }
        }
      }
      if (activate && !saved.isDemo) {
        unawaited(probeActiveServer());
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

  Future<void> activateSubscription(
    int subscriptionId, {
    bool autoPlay = false,
  }) async {
    await subscriptionRepo.setActive(subscriptionId);
    _selectedGroup = '全部';
    _qualityFilter = 'all';
    _searchQuery = '';
    _epgWarning = '';
    await reloadSubscriptions();
    if (autoPlay && _allChannels.isNotEmpty) {
      await playChannel(_allChannels.first);
    } else if (playback.currentChannel != null &&
        playback.subscription?.id != subscriptionId) {
      await playback.clearCurrentChannel();
    }
    unawaited(probeActiveServer());
  }

  Future<void> syncActiveSubscription() async {
    final active = _activeSubscription;
    if (active == null) return;
    await saveAndSyncSubscription(active, activate: true, syncNow: true);
  }

  Future<void> deleteSubscription(int subscriptionId) async {
    await subscriptionRepo.delete(subscriptionId);
    await reloadSubscriptions();
    if (playback.subscription?.id == subscriptionId) {
      await playback.clearCurrentChannel();
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    final mergeChanged = next.mergeQualityVariants != _settings.mergeQualityVariants;
    _settings = next;
    await settingsRepo.save(next);
    playback.updateSettings(next);
    notifyListeners();
    if (mergeChanged && _activeSubscription != null && !_activeSubscription!.isDemo) {
      unawaited(syncActiveSubscription().catchError((_) {}));
    }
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
