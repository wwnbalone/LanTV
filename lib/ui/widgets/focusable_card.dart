import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Unified focusable tile/button optimized for Android TV D-Pad, keyboard, mouse, and touch.
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.child,
    this.onPressed,
    this.autofocus = false,
    this.isSelected = false,
    this.borderRadius = 10,
    this.padding = EdgeInsets.zero,
    this.focusNode,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final bool autofocus;
  final bool isSelected;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final FocusNode? focusNode;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final borderColor = _focused
        ? AppTheme.accent
        : widget.isSelected
            ? AppTheme.accent.withValues(alpha: 0.7)
            : _hovered
                ? AppTheme.textMuted
                : Colors.transparent;

    final bgColor = widget.isSelected
        ? AppTheme.accentSoft
        : (_focused || _hovered)
            ? AppTheme.surfaceElevated
            : Colors.transparent;

    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onShowFocusHighlight: (v) {
        if (_focused != v) setState(() => _focused = v);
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
        color: bgColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: InkWell(
          onTap: widget.onPressed,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          focusColor: AppTheme.accentSoft,
          hoverColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: widget.padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: borderColor,
                width: _focused ? 2 : 1,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
