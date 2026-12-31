import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';

/// Frosted-glass surface for floating chrome (docks, drawers, command palette,
/// quality switcher, floating controls, HUDs, and toasts).
///
/// Automatically skips real-time [BackdropFilter] when:
/// - user picks [AppSurfaceMaterial.solid], or
/// - OS reduced motion (`MediaQuery.disableAnimationsOf`) is enabled.
///
/// Never wrap scrolling cards or list items in [FrostedSurface]; use
/// [GlassCard] instead to keep live blur layers strictly bounded.
class FrostedSurface extends StatelessWidget {
  const FrostedSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.padding,
    this.blurSigma,
    this.tintColor,
    this.darkVideo = false,
    this.isDock = false,
    this.showTopHighlight = true,
    this.showBorder = true,
    this.shadows,
    this.width,
    this.height,
    this.constraints,
  });

  final Widget child;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? blurSigma;
  final Color? tintColor;
  final bool darkVideo;
  final bool isDock;
  final bool showTopHighlight;
  final bool showBorder;
  final List<BoxShadow>? shadows;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final glass = AppTheme.glassOf(context);
    final useBlur = glass.material == AppSurfaceMaterial.frosted &&
        !AppMotion.reduced(context);
    final sigma = blurSigma ??
        (isDock ? glass.dockBlurSigma : glass.overlayBlurSigma);

    final Color effectiveTint;
    if (tintColor != null) {
      effectiveTint = tintColor!;
    } else if (darkVideo) {
      effectiveTint = useBlur
          ? glass.darkVideoGlass
          : const Color(0xDE141218);
    } else {
      final base = isDock ? glass.frostedDock : glass.frostedOverlay;
      if (!useBlur && glass.material == AppSurfaceMaterial.frosted) {
        effectiveTint = base.withValues(alpha: 0.96);
      } else {
        effectiveTint = base;
      }
    }

    final borderColor =
        darkVideo ? glass.darkVideoHairline : glass.hairline;
    final highlightColor =
        darkVideo ? glass.darkVideoTopHighlight : glass.topHighlight;

    final resolvedRadius = borderRadius.resolve(Directionality.of(context));

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: effectiveTint,
        borderRadius: resolvedRadius,
        border: showBorder ? Border.all(color: borderColor, width: 1) : null,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (showTopHighlight)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 1.5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        highlightColor.withValues(alpha: 0.0),
                        highlightColor,
                        highlightColor.withValues(alpha: 0.0),
                      ],
                      stops: const [0.04, 0.5, 0.96],
                    ),
                  ),
                ),
              ),
            ),
          if (padding != null) Padding(padding: padding!, child: child) else child,
        ],
      ),
    );

    if (useBlur && sigma > 0) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: surface,
      );
    }

    surface = ClipRRect(
      borderRadius: resolvedRadius,
      child: surface,
    );

    if (width != null ||
        height != null ||
        constraints != null ||
        (shadows != null && shadows!.isNotEmpty)) {
      surface = Container(
        width: width,
        height: height,
        constraints: constraints,
        decoration: (shadows != null && shadows!.isNotEmpty)
            ? BoxDecoration(
                borderRadius: resolvedRadius,
                boxShadow: shadows,
              )
            : null,
        child: surface,
      );
    }

    return surface;
  }
}

/// Zero-blur translucent glass card for scrolling lists, settings sections,
/// welcome cards, and grid tiles. Uses tinted surface + subtle hairline border
/// + optional top edge sheen without allocating any [BackdropFilter].
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.borderRadius = 18,
    this.padding,
    this.color,
    this.borderColor,
    this.showBorder = true,
    this.showTopHighlight = true,
    this.onTap,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final bool showBorder;
  final bool showTopHighlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = AppTheme.glassOf(context);
    final radius = BorderRadius.circular(borderRadius);
    final effectiveBorder = borderColor ?? glass.hairline;

    Widget content = Stack(
      fit: StackFit.passthrough,
      children: [
        if (showTopHighlight)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 1.0,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      glass.topHighlight.withValues(alpha: 0.0),
                      glass.topHighlight.withValues(
                        alpha: glass.topHighlight.a * 0.72,
                      ),
                      glass.topHighlight.withValues(alpha: 0.0),
                    ],
                    stops: const [0.06, 0.5, 0.94],
                  ),
                ),
              ),
            ),
          ),
        if (padding != null) Padding(padding: padding!, child: child) else child,
      ],
    );

    if (onTap != null) {
      content = InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: content,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: color ?? glass.surfaceGlass,
        borderRadius: radius,
        border: showBorder
            ? Border.all(color: effectiveBorder, width: 1)
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: content,
      ),
    );
  }
}

/// Smooth sliding-pill segmented control driven by [AnimatedPositioned].
class SlidingPillSegment<T> extends StatelessWidget {
  const SlidingPillSegment({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
    this.height = 36,
    this.borderRadius = 12,
    this.padding = const EdgeInsets.all(3),
    this.backgroundColor,
    this.pillColor,
    this.selectedForegroundColor,
    this.unselectedForegroundColor,
  });

  final List<({T value, String label, IconData? icon, Key? key})> items;
  final T selectedValue;
  final ValueChanged<T> onSelected;
  final double height;
  final double borderRadius;
  final EdgeInsets padding;
  final Color? backgroundColor;
  final Color? pillColor;
  final Color? selectedForegroundColor;
  final Color? unselectedForegroundColor;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    final duration = AppMotion.resolve(context, AppMotion.standard);
    final selectedIdx = items
        .indexWhere((item) => item.value == selectedValue)
        .clamp(0, items.length - 1);
    final innerRadius = (borderRadius - padding.vertical * 0.5).clamp(4.0, 999.0);
    final activeFg = selectedForegroundColor ?? c.onPrimaryContainer;
    final idleFg = unselectedForegroundColor ?? c.onSurfaceVar;

    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surfaceContainer,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: glass.hairline, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final slotWidth = constraints.maxWidth / items.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: duration,
                curve: AppMotion.emphasizedCurve,
                left: slotWidth * selectedIdx,
                top: 0,
                bottom: 0,
                width: slotWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pillColor ?? c.primaryContainer,
                    borderRadius: BorderRadius.circular(innerRadius),
                    border: Border.all(
                      color: glass.topHighlight.withValues(
                        alpha: glass.topHighlight.a * 0.65,
                      ),
                      width: 0.8,
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in items)
                    Expanded(
                      child: InkWell(
                        key: item.key,
                        borderRadius: BorderRadius.circular(innerRadius),
                        onTap: () => onSelected(item.value),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (item.icon != null) ...[
                                Icon(
                                  item.icon,
                                  size: 14,
                                  color: item.value == selectedValue
                                      ? activeFg
                                      : idleFg,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  curve: AppMotion.standardCurve,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelLarge!
                                      .copyWith(
                                        fontSize: 12,
                                        fontWeight: item.value == selectedValue
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: item.value == selectedValue
                                            ? activeFg
                                            : idleFg,
                                      ),
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
