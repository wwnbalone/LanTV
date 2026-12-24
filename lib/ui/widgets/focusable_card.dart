import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Unified 10-foot focusable card optimized for Android TV D-Pad, keyboard,
/// mouse hover, and touch. Shows crisp glowing border and subtle scale lift
/// when focused by a remote or keyboard.
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.child,
    this.onPressed,
    this.onFocusChange,
    this.autofocus = false,
    this.isSelected = false,
    this.borderRadius = 12,
    this.padding = EdgeInsets.zero,
    this.focusNode,
    this.backgroundColor,
    this.selectedColor,
    this.borderColor,
    this.enableScale = true,
  });

  final Widget child;
  final VoidCallback? onPressed;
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

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final effectiveBorder = _focused
        ? AppTheme.accent
        : widget.isSelected
            ? AppTheme.accent.withValues(alpha: 0.72)
            : _hovered
                ? AppTheme.borderStrong
                : (widget.borderColor ?? Colors.transparent);

    final effectiveBg = widget.isSelected
        ? (widget.selectedColor ?? AppTheme.accentSoft)
        : _focused
            ? AppTheme.surfaceFocus
            : _hovered
                ? AppTheme.surfaceElevated
                : (widget.backgroundColor ?? Colors.transparent);

    final cardContent = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: effectiveBorder,
          width: _focused ? 2.2 : (widget.isSelected ? 1.4 : 1),
        ),
        boxShadow: _focused
            ? const [
                BoxShadow(
                  color: AppTheme.accentGlow,
                  blurRadius: 14,
                  spreadRadius: -2,
                ),
              ]
            : null,
      ),
      child: widget.child,
    );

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
          borderRadius: BorderRadius.circular(widget.borderRadius),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          splashColor: AppTheme.accentSoft,
          child: widget.enableScale
              ? AnimatedScale(
                  scale: _focused ? 1.02 : 1.0,
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  child: cardContent,
                )
              : cardContent,
        ),
      ),
    );
  }
}
