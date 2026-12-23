import 'package:material_ui/material_ui.dart';

import '../../core/models/channel.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'focusable_card.dart';

/// Virtualized channel drawer with group pills, search bar, favorites, live EPG subtitle,
/// and catchup/multi-line badges. Works inside floating wide overlays or mobile tabs.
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
    final currentId = controller.playback.currentChannel?.id;
    final channels = controller.filteredChannels;
    final groups = controller.groups;

    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
          child: Row(
            children: [
              const Icon(Icons.live_tv_rounded, size: 18, color: AppTheme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  controller.activeSubscription?.name ?? '频道列表',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppTheme.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${channels.length}',
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
              if (onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  color: AppTheme.textSecondary,
                  onPressed: onClose,
                  tooltip: '关闭',
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            onChanged: controller.setSearchQuery,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              hintText: '搜索频道名或台号...',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 34,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            scrollDirection: Axis.horizontal,
            itemCount: groups.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final g = groups[idx];
              final selected = g == controller.selectedGroup;
              return ChoiceChip(
                label: Text(g),
                selected: selected,
                onSelected: (_) => controller.selectGroup(g),
                labelStyle: TextStyle(
                  fontSize: 12,
                  color: selected ? AppTheme.accent : AppTheme.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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
        ),
        const SizedBox(height: 8),
        const Divider(),
        Expanded(
          child: channels.isEmpty
              ? Center(
                  child: Text(
                    controller.activeSubscription == null
                        ? '请先在订阅管理中添加源或载入演示源'
                        : '没有匹配的频道',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  itemCount: channels.length,
                  itemExtent: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  itemBuilder: (context, idx) {
                    final ch = channels[idx];
                    final isCurrent = ch.id != null && ch.id == currentId;
                    final nowProg = controller.currentProgramFor(ch);

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: FocusableCard(
                        isSelected: isCurrent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        onPressed: () {
                          controller.playChannel(ch);
                          onChannelSelected?.call(ch);
                        },
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${ch.channelNumber}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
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
                              width: 44,
                              height: 30,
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
                                            fontSize: 13,
                                            fontWeight: isCurrent
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: isCurrent
                                                ? AppTheme.accent
                                                : AppTheme.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (ch.supportsCatchup) ...[
                                        const SizedBox(width: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppTheme.catchupGreen
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            '回看',
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.catchupGreen,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (ch.sources.length > 1) ...[
                                        const SizedBox(width: 4),
                                        Text(
                                          '${ch.sources.length}线',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    nowProg?.title ?? ch.groupTitle,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                ch.isFavorite
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 18,
                                color: ch.isFavorite
                                    ? Colors.amber
                                    : AppTheme.textMuted,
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
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    if (isEmbedded) {
      return ColoredBox(color: AppTheme.surface, child: body);
    }
    return Container(
      width: 340,
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.94),
        border: const Border(right: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(child: body),
    );
  }
}
