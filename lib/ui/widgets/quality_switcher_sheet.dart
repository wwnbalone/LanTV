import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'focusable_card.dart';
import 'frosted_surface.dart';
import 'quality_badge.dart';

/// Clean Material 3 tonal quality / route switcher overlay invoked with `Q`
/// or OSD quality button.
class QualitySwitcherOverlay extends StatelessWidget {
  const QualitySwitcherOverlay({
    super.key,
    required this.controller,
    required this.onClose,
    this.onSelected,
  });

  final AppController controller;
  final VoidCallback onClose;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    final playback = controller.playback;
    final ch = playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return const SizedBox.shrink();

    final activeIdx = playback.activeSourceIndex;

    final maxHeight = math.min(520.0, MediaQuery.sizeOf(context).height * 0.84);

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: ColoredBox(
          color: glass.overlayScrim,
          child: SafeArea(
            child: Center(
              child: GestureDetector(
                onTap: () {},
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: FrostedSurface(
                    constraints: BoxConstraints(
                      maxWidth: 440,
                      maxHeight: maxHeight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    blurSigma: glass.overlayBlurSigma,
                    padding: const EdgeInsets.all(20),
                    shadows: const [
                      BoxShadow(
                        color: Colors.black38,
                        blurRadius: 30,
                        offset: Offset(0, 12),
                      ),
                    ],
                    child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.high_quality_rounded,
                        color: c.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '切换画质与线路',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: c.onSurface,
                              ),
                            ),
                            Text(
                              ch.name,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.onSurfaceVar,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 19),
                        color: c.onSurfaceVar,
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: ch.sources.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final src = ch.sources[idx];
                        final isActive = idx == activeIdx;
                        final badge = src.qualityTag.isNotEmpty
                            ? src.qualityTag
                            : src.label;
                        final subtitleParts = <String>[
                          if (src.height > 0) '${src.height}p',
                          if (src.range.isNotEmpty) src.range,
                          if (src.latencyMs > 0) '${src.latencyMs}ms',
                          if (src.score > 0) '评分 ${src.score}',
                        ];
                        return FocusableCard(
                          autofocus: isActive,
                          isSelected: isActive,
                          borderRadius: 12,
                          backgroundColor: c.surfaceContainer,
                          selectedColor: c.primaryContainer,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onPressed: () {
                            controller.switchSourceLine(idx);
                            onSelected?.call(idx);
                            onClose();
                          },
                          child: Row(
                            children: [
                              QualityBadge(label: badge),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      src.label.isNotEmpty
                                          ? src.label
                                          : '线路 ${idx + 1}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: isActive
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isActive
                                            ? c.onPrimaryContainer
                                            : c.onSurface,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (subtitleParts.isNotEmpty)
                                      Text(
                                        subtitleParts.join(' · '),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: isActive
                                              ? c.onPrimaryContainer
                                                  .withValues(alpha: 0.78)
                                              : c.onSurfaceVar,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                ),
                              ),
                              if (isActive)
                                Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: c.onPrimaryContainer,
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
      ),
    ),
    ),
    );
  }
}
