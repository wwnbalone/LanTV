import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_theme.dart';

/// Restrained Material 3 tonal focusable surface optimized for mouse hover,
/// touch, keyboard, and Android TV D-Pad (`tvInvertedFocus: true`).
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.onFocusChange,
    this.autofocus = false,
    this.isSelected = false,
    this.borderRadius = 12,
    this.padding = EdgeInsets.zero,
    this.focusNode,
    this.backgroundColor,
    this.selectedColor,
    this.borderColor,
    this.enableScale = false,
    this.tvInvertedFocus = false,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onFocusChange;
  final bool autofocus;
  final bool isSelected;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final FocusNode? focusNode;
  final Color? backgroundColor;
  final Color? selectedColor;
  final Color? borderColor;
  final bool enableScale;
  final bool tvInvertedFocus;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    final duration = AppMotion.resolve(context, AppMotion.fast);

    final Color effectiveBg;
    if (widget.tvInvertedFocus && (_focused || widget.isSelected)) {
      effectiveBg = widget.selectedColor ?? const Color(0xFFE5E7EC);
    } else if (widget.isSelected) {
      effectiveBg = widget.selectedColor ?? c.primaryContainer;
    } else if (_focused) {
      effectiveBg = widget.tvInvertedFocus
          ? Colors.white.withValues(alpha: 0.14)
          : c.surfaceHigh;
    } else if (_hovered) {
      effectiveBg = c.surfaceContainer;
    } else {
      effectiveBg = widget.backgroundColor ?? Colors.transparent;
    }

    final Color effectiveBorder;
    if (widget.tvInvertedFocus) {
      effectiveBorder = Colors.transparent;
    } else if (_focused) {
      effectiveBorder = c.primary.withValues(alpha: 0.72);
    } else if (_hovered && widget.borderColor == null) {
      effectiveBorder = glass.hairline;
    } else if (widget.borderColor != null) {
      effectiveBorder = widget.borderColor!;
    } else {
      effectiveBorder = Colors.transparent;
    }

    final content = AnimatedContainer(
      duration: duration,
      curve: AppMotion.standardCurve,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: effectiveBorder == Colors.transparent
            ? null
            : Border.all(color: effectiveBorder, width: _focused ? 1.5 : 1),
      ),
      child: widget.child,
    );

    final double targetScale;
    if (_pressed && !AppMotion.reduced(context)) {
      targetScale = 0.985;
    } else if (_focused && (widget.enableScale || widget.tvInvertedFocus)) {
      targetScale = 1.02;
    } else {
      targetScale = 1.0;
    }

    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onShowFocusHighlight: (v) {
        if (_focused != v) {
          setState(() => _focused = v);
          widget.onFocusChange?.call(v);
        }
      },
      onShowHoverHighlight: (v) {
        if (_hovered != v) setState(() => _hovered = v);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: InkWell(
          onTap: widget.onPressed,
          onLongPress: widget.onLongPress,
          onHighlightChanged: (v) {
            if (_pressed != v) setState(() => _pressed = v);
          },
          borderRadius: BorderRadius.circular(widget.borderRadius),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          splashColor: c.primaryContainer.withValues(alpha: 0.45),
          child: AnimatedScale(
            scale: targetScale,
            duration: duration,
            curve: AppMotion.standardCurve,
            child: content,
          ),
        ),
      ),
    );
  }
}
