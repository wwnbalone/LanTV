import 'package:material_ui/material_ui.dart';

import '../../core/models/channel.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'focusable_card.dart';
import 'quality_badge.dart';

/// Classic broadcast TV live channel drawer:
/// - Floating wide mode: dual-pane (left vertical group rail including `收藏` & `最近`
///   + right virtualized channel list with inline multi-quality switcher on the active channel)
/// - Embedded compact mode: horizontal group strip + full-width virtualized list
class ChannelDrawer extends StatelessWidget {
  const ChannelDrawer({
    super.key,
    required this.controller,
    this.onChannelSelected,
    this.onClose,
    this.isEmbedded = false,
  });

  final AppController controller;
  final ValueChanged<Channel>? onChannelSelected;
  final VoidCallback? onClose;
  final bool isEmbedded;

  @override
  Widget build(BuildContext context) {
    if (isEmbedded) {
      return ColoredBox(
        color: AppTheme.surface,
        child: Column(
          children: [
            _buildHeader(compact: true),
            _buildSearchBar(),
            const SizedBox(height: 8),
            _buildHorizontalGroups(),
            const SizedBox(height: 8),
            const Divider(),
            Expanded(child: _buildChannelList(context)),
          ],
        ),
      );
    }

    return Container(
      width: 530,
      decoration: const BoxDecoration(
        color: AppTheme.overlayBackdrop,
        border: Border(right: BorderSide(color: AppTheme.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 28,
            offset: Offset(8, 0),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            // Left vertical group rail
            Container(
              width: 132,
              decoration: const BoxDecoration(
                color: AppTheme.bg,
                border: Border(right: BorderSide(color: AppTheme.borderSubtle)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 16, 12, 10),
                    child: Text(
                      '频道分组',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ),
                  Expanded(child: _buildVerticalGroups()),
                ],
              ),
            ),
            // Right channel pane
            Expanded(
              child: Column(
                children: [
                  _buildHeader(compact: false),
                  _buildSearchBar(),
                  const SizedBox(height: 8),
                  const Divider(),
                  Expanded(child: _buildChannelList(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader({required bool compact}) {
    final count = controller.filteredChannels.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 12 : 14, 12, 8, 8),
      child: Row(
        children: [
          const Icon(Icons.live_tv_rounded, size: 18, color: AppTheme.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.selectedGroup,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppTheme.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  controller.activeSubscription?.name ?? '频道列表',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: Text(
              '$count 台',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          if (onClose != null)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              color: AppTheme.textSecondary,
              onPressed: onClose,
              tooltip: '关闭 (Esc)',
            ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: TextField(
        onChanged: controller.setSearchQuery,
        style: const TextStyle(fontSize: 13),
        decoration: const InputDecoration(
          hintText: '搜索台名或台号...',
          prefixIcon: Icon(Icons.search_rounded, size: 18),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 9, horizontal: 10),
        ),
      ),
    );
  }

  Widget _buildVerticalGroups() {
    final groups = controller.groups;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      itemCount: groups.length,
      itemBuilder: (context, idx) {
        final g = groups[idx];
        final selected = g == controller.selectedGroup;
        final count = controller.groupCounts[g] ?? 0;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: FocusableCard(
            isSelected: selected,
            enableScale: false,
            borderRadius: 10,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            onPressed: () => controller.selectGroup(g),
            child: Row(
              children: [
                if (g == '收藏') ...[
                  Icon(
                    Icons.star_rounded,
                    size: 13,
                    color: selected ? Colors.amber : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 4),
                ] else if (g == '最近') ...[
                  Icon(
                    Icons.schedule_rounded,
                    size: 13,
                    color: selected ? AppTheme.accent : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    g,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color:
                          selected ? AppTheme.accent : AppTheme.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: selected ? AppTheme.accent : AppTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHorizontalGroups() {
    final groups = controller.groups;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        scrollDirection: Axis.horizontal,
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, idx) {
          final g = groups[idx];
          final selected = g == controller.selectedGroup;
          final count = controller.groupCounts[g] ?? 0;
          return ChoiceChip(
            label: Text('$g $count'),
            selected: selected,
            onSelected: (_) => controller.selectGroup(g),
            labelStyle: TextStyle(
              fontSize: 11.5,
              color: selected ? AppTheme.accent : AppTheme.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
            backgroundColor: AppTheme.surfaceElevated,
            selectedColor: AppTheme.accentSoft,
            side: BorderSide(
              color: selected ? AppTheme.accent : AppTheme.border,
            ),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          );
        },
      ),
    );
  }

  Widget _buildChannelList(BuildContext context) {
    final currentId = controller.playback.currentChannel?.id;
    final activeSourceIdx = controller.playback.activeSourceIndex;
    final channels = controller.filteredChannels;
    final nowUtc = DateTime.now().toUtc();

    if (channels.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            controller.activeSubscription == null
                ? '尚未连接订阅源\n请在「订阅与网关」中配置或载入演示源'
                : '当前筛选下没有匹配的频道',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: channels.length,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      itemBuilder: (context, idx) {
        final ch = channels[idx];
        final isCurrent = ch.id != null && ch.id == currentId;
        final nowProg = controller.currentProgramFor(ch);
        final qualityBadge = ch.bestQualityBadge;
        final showInlineQualities = isCurrent && ch.sources.length > 1;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: FocusableCard(
            autofocus: isCurrent && !isEmbedded,
            isSelected: isCurrent,
            enableScale: false,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            onPressed: () {
              controller.playChannel(ch);
              onChannelSelected?.call(ch);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(
                        '${ch.channelNumber}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isCurrent
                              ? AppTheme.accent
                              : AppTheme.textMuted,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    ChannelLogo(
                      name: ch.name,
                      logoUrl: ch.logoUrl,
                      epgIconUrl: controller.epgIconFor(ch),
                      width: 46,
                      height: 32,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ch.name,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: isCurrent
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: isCurrent
                                        ? AppTheme.accent
                                        : AppTheme.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (qualityBadge.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                QualityBadge(
                                  label: qualityBadge,
                                  compact: true,
                                ),
                              ],
                              if (ch.sources.length > 1) ...[
                                const SizedBox(width: 3),
                                MultiQualityPill(
                                  count: ch.sources.length,
                                  compact: true,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            nowProg?.title ?? ch.groupTitle,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (nowProg != null) ...[
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: nowProg.progressAt(nowUtc),
                                minHeight: 2.5,
                                backgroundColor: AppTheme.border,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isCurrent
                                      ? AppTheme.accent
                                      : AppTheme.hdCyan,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        ch.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 18,
                        color:
                            ch.isFavorite ? Colors.amber : AppTheme.textMuted,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      tooltip: ch.isFavorite ? '取消收藏' : '收藏频道',
                      onPressed: () => controller.toggleFavorite(ch),
                    ),
                  ],
                ),
                if (showInlineQualities) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 30),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (var i = 0; i < ch.sources.length; i++)
                          ChoiceChip(
                            label: Text(ch.sources[i].displayTag),
                            selected: i == activeSourceIdx,
                            onSelected: (_) => controller.switchSourceLine(i),
                            labelStyle: TextStyle(
                              fontSize: 10.5,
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
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
