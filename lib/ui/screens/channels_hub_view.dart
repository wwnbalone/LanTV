import 'package:material_ui/material_ui.dart';

import '../../core/models/channel.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/channel_logo.dart';
import '../widgets/focusable_card.dart';
import '../widgets/quality_badge.dart';

/// Cinema channel wall hub:
/// - Hero card resuming the currently playing channel with live server status
/// - Recently watched horizontal shortcut strip
/// - Group & quality filter bar (`全部` / `仅 4K` / `仅回看`) + search
/// - Adaptive 1–4 column TV/desktop focusable channel grid
class ChannelsHubView extends StatefulWidget {
  const ChannelsHubView({
    super.key,
    required this.controller,
    required this.onPlayAndEnterPlayer,
    required this.onOpenQualitySwitcher,
    required this.onOpenSubscriptions,
  });

  final AppController controller;
  final ValueChanged<Channel> onPlayAndEnterPlayer;
  final VoidCallback onOpenQualitySwitcher;
  final VoidCallback onOpenSubscriptions;

  @override
  State<ChannelsHubView> createState() => _ChannelsHubViewState();
}

class _ChannelsHubViewState extends State<ChannelsHubView> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.controller.searchQuery;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.controller;
    final playback = app.playback;
    final current = playback.currentChannel;
    final channels = app.filteredChannels;
    final recent = app.recentChannels;
    final nowUtc = DateTime.now().toUtc();

    return ColoredBox(
      color: AppTheme.bg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final crossAxisCount = width >= 1220
              ? 4
              : width >= 900
                  ? 3
                  : width >= 540
                      ? 2
                      : 1;
          final horizontalPad = width >= 900 ? 28.0 : 16.0;

          return CustomScrollView(
            slivers: [
              // Top header + Hero banner
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPad,
                  22,
                  horizontalPad,
                  14,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTopBar(app),
                      if (app.epgWarning.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _WarningBanner(
                          text: app.epgWarning,
                          onDismiss: app.clearError,
                        ),
                      ],
                      if (current != null) ...[
                        const SizedBox(height: 16),
                        _HeroNowPlayingCard(
                          channel: current,
                          app: app,
                          nowUtc: nowUtc,
                          onWatch: () => widget.onPlayAndEnterPlayer(current),
                          onSwitchQuality: widget.onOpenQualitySwitcher,
                          onToggleFavorite: () => app.toggleFavorite(current),
                        ),
                      ],
                      if (recent.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        const Text(
                          '最近观看',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 58,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: recent.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final ch = recent[idx];
                              final isCur = ch.id == current?.id;
                              return FocusableCard(
                                isSelected: isCur,
                                backgroundColor: AppTheme.surfaceElevated,
                                borderColor: AppTheme.borderSubtle,
                                borderRadius: 11,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                onPressed: () => widget.onPlayAndEnterPlayer(ch),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ChannelLogo(
                                      name: ch.name,
                                      logoUrl: ch.logoUrl,
                                      width: 36,
                                      height: 24,
                                    ),
                                    const SizedBox(width: 8),
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 140),
                                      child: Text(
                                        ch.name,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: isCur
                                              ? AppTheme.accent
                                              : AppTheme.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (ch.bestQualityBadge.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      QualityBadge(
                                        label: ch.bestQualityBadge,
                                        compact: true,
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      _buildFilterRow(app, width),
                    ],
                  ),
                ),
              ),

              // Channel Grid
              if (channels.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.tv_off_rounded,
                            size: 44,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            '当前筛选条件下没有频道',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              app.setSearchQuery('');
                              app.setQualityFilter('all');
                              app.selectGroup('全部');
                            },
                            child: const Text('重置筛选'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    4,
                    horizontalPad,
                    28,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 124,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) {
                        final ch = channels[idx];
                        final isCurrent =
                            ch.id != null && ch.id == current?.id;
                        final prog = app.currentProgramFor(ch);
                        return _ChannelWallCard(
                          channel: ch,
                          isCurrent: isCurrent,
                          currentProgramTitle: prog?.title ?? '',
                          progress: prog?.progressAt(nowUtc),
                          onTap: () => widget.onPlayAndEnterPlayer(ch),
                          onToggleFavorite: () => app.toggleFavorite(ch),
                        );
                      },
                      childCount: channels.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopBar(AppController app) {
    final activeSub = app.activeSubscription;
    final probe = app.activeServerStatus;
    String statusLabel;
    bool isOnline = true;
    bool isWarn = false;

    if (activeSub == null) {
      statusLabel = '未连接';
      isOnline = false;
    } else if (activeSub.isDemo) {
      statusLabel = '离线演示模式';
      isWarn = true;
    } else if (probe != null) {
      isOnline = probe.reachable;
      isWarn = probe.reachable && !probe.isReady;
      final extra = (probe.activeClients != null && probe.maxClients != null)
          ? ' · 并发 ${probe.activeClients}/${probe.maxClients}'
          : '';
      statusLabel = probe.reachable
          ? '${probe.serverKindLabel} · ${app.allChannels.length} 台$extra'
          : '服务离线';
    } else {
      statusLabel = '${activeSub.relayConfig.relayType.shortLabel} · ${app.allChannels.length} 台';
    }

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '频道墙',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              activeSub?.name ?? '尚未选择订阅源',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ServerStatusPill(
              label: statusLabel,
              isOnline: isOnline,
              isWarning: isWarn,
              onTap: widget.onOpenSubscriptions,
            ),
            IconButton(
              onPressed: app.isSyncing ? null : app.syncActiveSubscription,
              icon: const Icon(Icons.refresh_rounded, size: 20),
              tooltip: '刷新频道清单',
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilterRow(AppController app, double width) {
    final groups = app.groups;
    final showSearchInline = width >= 720;

    final qualityPills = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final entry in const [
          ('all', '全部画质'),
          ('uhd', '仅 4K 超高清'),
          ('multi', '多画质频道'),
        ])
          ChoiceChip(
            label: Text(entry.$2),
            selected: app.qualityFilter == entry.$1,
            onSelected: (_) => app.setQualityFilter(entry.$1),
            labelStyle: TextStyle(
              fontSize: 11.5,
              fontWeight: app.qualityFilter == entry.$1
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: app.qualityFilter == entry.$1
                  ? AppTheme.accent
                  : AppTheme.textSecondary,
            ),
            backgroundColor: AppTheme.surfaceElevated,
            selectedColor: AppTheme.accentSoft,
            side: BorderSide(
              color: app.qualityFilter == entry.$1
                  ? AppTheme.accent
                  : AppTheme.border,
            ),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );

    final searchBox = SizedBox(
      width: showSearchInline ? 240 : double.infinity,
      child: TextField(
        controller: _searchCtrl,
        onChanged: app.setSearchQuery,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: '搜索频道名或台号...',
          prefixIcon: const Icon(Icons.search_rounded, size: 18),
          suffixIcon: _searchCtrl.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () {
                    _searchCtrl.clear();
                    app.setSearchQuery('');
                    setState(() {});
                  },
                )
              : null,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 9,
            horizontal: 10,
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: groups.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final g = groups[idx];
              final sel = g == app.selectedGroup;
              final cnt = app.groupCounts[g] ?? 0;
              return ChoiceChip(
                label: Text('$g $cnt'),
                selected: sel,
                onSelected: (_) => app.selectGroup(g),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  color: sel ? AppTheme.accent : AppTheme.textSecondary,
                ),
                backgroundColor: AppTheme.surfaceElevated,
                selectedColor: AppTheme.accentSoft,
                side: BorderSide(color: sel ? AppTheme.accent : AppTheme.border),
                visualDensity: VisualDensity.compact,
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        if (showSearchInline)
          Row(
            children: [
              Expanded(child: qualityPills),
              const SizedBox(width: 12),
              searchBox,
            ],
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              searchBox,
              const SizedBox(height: 8),
              qualityPills,
            ],
          ),
      ],
    );
  }
}

class _HeroNowPlayingCard extends StatelessWidget {
  const _HeroNowPlayingCard({
    required this.channel,
    required this.app,
    required this.nowUtc,
    required this.onWatch,
    required this.onSwitchQuality,
    required this.onToggleFavorite,
  });

  final Channel channel;
  final AppController app;
  final DateTime nowUtc;
  final VoidCallback onWatch;
  final VoidCallback onSwitchQuality;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final prog = app.currentProgramFor(channel);
    final activeQuality =
        app.playback.activeSource?.displayTag ?? channel.bestQualityBadge;
    final activeSourceIdx = app.playback.activeSourceIndex;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF132238), Color(0xFF0E1522)],
        ),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 14,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChannelLogo(
                    name: channel.name,
                    logoUrl: channel.logoUrl,
                    width: 68,
                    height: 46,
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const LiveStatusPill(isCatchup: false, compact: true),
                            if (activeQuality.isNotEmpty)
                              QualityBadge(label: activeQuality, compact: true),
                            if (channel.sources.length > 1)
                              MultiQualityPill(
                                count: channel.sources.length,
                                compact: true,
                              ),
                            StreamTelemetryPill(
                              diagnostics: app.playback.engineState.diagnostics,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${channel.channelNumber}. ${channel.name}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          prog?.title ?? '${channel.groupTitle} · 正在直播',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (prog != null) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: 240,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: prog.progressAt(nowUtc),
                                minHeight: 3.5,
                                backgroundColor: AppTheme.borderStrong,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppTheme.accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    icon: Icon(
                      channel.isFavorite
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: channel.isFavorite
                          ? Colors.amber
                          : AppTheme.textSecondary,
                    ),
                    tooltip: channel.isFavorite ? '取消收藏' : '收藏当前台',
                    onPressed: onToggleFavorite,
                  ),
                  if (channel.sources.length > 1)
                    OutlinedButton.icon(
                      onPressed: onSwitchQuality,
                      icon: const Icon(Icons.high_quality_rounded, size: 18),
                      label: const Text('画质弹窗'),
                    ),
                  FilledButton.icon(
                    onPressed: onWatch,
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: const Text('全屏观看'),
                  ),
                ],
              ),
            ],
          ),
          if (channel.sources.length > 1) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  '快捷画质：',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                ),
                for (var i = 0; i < channel.sources.length; i++)
                  ChoiceChip(
                    label: Text(channel.sources[i].displayTag),
                    selected: i == activeSourceIdx,
                    onSelected: (_) => app.switchSourceLine(i),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: i == activeSourceIdx
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i == activeSourceIdx
                          ? AppTheme.accent
                          : AppTheme.textSecondary,
                    ),
                    backgroundColor: AppTheme.surface,
                    selectedColor: AppTheme.accentSoft,
                    side: BorderSide(
                      color: i == activeSourceIdx
                          ? AppTheme.accent
                          : AppTheme.border,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ChannelWallCard extends StatelessWidget {
  const _ChannelWallCard({
    required this.channel,
    required this.isCurrent,
    required this.currentProgramTitle,
    this.progress,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final Channel channel;
  final bool isCurrent;
  final String currentProgramTitle;
  final double? progress;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final badge = channel.bestQualityBadge;

    return FocusableCard(
      isSelected: isCurrent,
      backgroundColor: AppTheme.surfaceElevated,
      borderColor: AppTheme.borderSubtle,
      borderRadius: 14,
      padding: const EdgeInsets.all(14),
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ChannelLogo(
                name: channel.name,
                logoUrl: channel.logoUrl,
                width: 48,
                height: 34,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${channel.channelNumber}. ${channel.name}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isCurrent
                            ? AppTheme.accent
                            : AppTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (badge.isNotEmpty)
                          QualityBadge(label: badge, compact: true),
                        if (channel.sources.length > 1)
                          MultiQualityPill(
                            count: channel.sources.length,
                            compact: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  channel.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: 18,
                  color: channel.isFavorite ? Colors.amber : AppTheme.textMuted,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                tooltip: channel.isFavorite ? '取消收藏' : '收藏',
                onPressed: onToggleFavorite,
              ),
            ],
          ),
          const Spacer(),
          Text(
            currentProgramTitle.isNotEmpty
                ? currentProgramTitle
                : channel.groupTitle,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          if (progress != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2.5,
                backgroundColor: AppTheme.border,
                valueColor: AlwaysStoppedAnimation<Color>(
                  isCurrent ? AppTheme.accent : AppTheme.hdCyan,
                ),
              ),
            )
          else
            Row(
              children: [
                if (isCurrent)
                  const Text(
                    '正在播放',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.accent,
                    ),
                  )
                else
                  Text(
                    channel.groupTitle,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppTheme.textMuted,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({required this.text, required this.onDismiss});

  final String text;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x1FFBBF24),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.warnAmber.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: AppTheme.warnAmber,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: AppTheme.warnAmber),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 16),
            color: AppTheme.warnAmber,
            visualDensity: VisualDensity.compact,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
