import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'focusable_card.dart';
import 'quality_badge.dart';

/// Frosted glass quality / route switcher overlay invoked with `Q` key or OSD badge.
/// Designed for effortless D-Pad `↑/↓ + OK` switching across 4K HDR / 4K SDR / 1080P / 1080i.
class QualitySwitcherOverlay extends StatelessWidget {
  const QualitySwitcherOverlay({
    super.key,
    required this.controller,
    required this.onClose,
  });

  final AppController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final playback = controller.playback;
    final ch = playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return const SizedBox.shrink();

    final activeIdx = playback.activeSourceIndex;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onClose,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: GestureDetector(
            onTap: () {}, // Keep taps inside card from closing overlay
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.overlayBackdrop,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.borderStrong),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 32,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.high_quality_rounded,
                        color: AppTheme.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '切换画质与线路',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              ch.name,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 19),
                        color: AppTheme.textSecondary,
                        onPressed: onClose,
                        tooltip: '关闭 (Esc)',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: ch.sources.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final src = ch.sources[idx];
                        final isSelected = idx == activeIdx;
                        final metaParts = <String>[
                          if (src.score > 0) '评分 ${src.score}',
                          if (src.latencyMs >= 0) '${src.latencyMs} ms',
                        ];
                        return FocusableCard(
                          autofocus: isSelected,
                          isSelected: isSelected,
                          enableScale: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onPressed: () {
                            controller.switchSourceLine(idx);
                            onClose();
                          },
                          child: Row(
                            children: [
                              if (src.qualityTag.isNotEmpty) ...[
                                QualityBadge(label: src.qualityTag),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      src.label,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: isSelected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isSelected
                                            ? AppTheme.accent
                                            : AppTheme.textPrimary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (metaParts.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          metaParts.join(' · '),
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppTheme.accent,
                                  size: 20,
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the quality switcher as a compact bottom sheet on mobile screens.
Future<void> showQualitySwitcherSheet(
  BuildContext context,
  AppController controller,
) {
  final ch = controller.playback.currentChannel;
  if (ch == null || ch.sources.isEmpty) return Future<void>.value();
  final activeIdx = controller.playback.activeSourceIndex;

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppTheme.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${ch.name} · 切换画质/线路',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: ch.sources.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final src = ch.sources[idx];
                    final isSelected = idx == activeIdx;
                    return FocusableCard(
                      isSelected: isSelected,
                      enableScale: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onPressed: () {
                        controller.switchSourceLine(idx);
                        Navigator.of(ctx).pop();
                      },
                      child: Row(
                        children: [
                          if (src.qualityTag.isNotEmpty) ...[
                            QualityBadge(label: src.qualityTag),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Text(
                              src.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? AppTheme.accent
                                    : AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          if (isSelected)
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppTheme.accent,
                              size: 20,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
