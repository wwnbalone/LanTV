import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/channel.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'frosted_surface.dart';

/// IPTVnator-inspired global Command Palette (`Ctrl+K` / `/`) for instant
/// keyboard-driven channel search and zapping.
class CommandPaletteDialog extends StatefulWidget {
  const CommandPaletteDialog({
    super.key,
    required this.controller,
    required this.onSelect,
    required this.onClose,
  });

  final AppController controller;
  final ValueChanged<Channel> onSelect;
  final VoidCallback onClose;

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  List<Channel> _matchedChannels() {
    final q = _input.text.trim().toLowerCase();
    final all = widget.controller.allChannels;
    if (q.isEmpty) {
      final recent = widget.controller.recentChannels;
      final rest = all.where((ch) => !recent.any((r) => r.id == ch.id));
      return [...recent, ...rest].take(40).toList(growable: false);
    }
    return all.where((ch) {
      final epg = widget.controller.currentProgramFor(ch)?.title ?? '';
      return ch.name.toLowerCase().contains(q) ||
          ch.tvgName.toLowerCase().contains(q) ||
          ch.groupTitle.toLowerCase().contains(q) ||
          ch.channelNumber.toString().contains(q) ||
          epg.toLowerCase().contains(q);
    }).take(40).toList(growable: false);
  }

  void _commitSelection(List<Channel> items) {
    if (items.isEmpty) return;
    final idx = _selectedIndex.clamp(0, items.length - 1);
    widget.onSelect(items[idx]);
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    final items = _matchedChannels();
    final safeIdx = items.isEmpty ? 0 : _selectedIndex.clamp(0, items.length - 1);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: ColoredBox(
        color: glass.overlayScrim,
        child: Align(
          alignment: const Alignment(0, -0.45),
          child: GestureDetector(
            onTap: () {},
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.escape) {
                  widget.onClose();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  if (items.isNotEmpty) {
                    setState(() {
                      _selectedIndex = (safeIdx + 1) % items.length;
                    });
                  }
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  if (items.isNotEmpty) {
                    setState(() {
                      _selectedIndex =
                          (safeIdx - 1 + items.length) % items.length;
                    });
                  }
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                  _commitSelection(items);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: FrostedSurface(
                  width: 520,
                  constraints: const BoxConstraints(maxHeight: 440),
                  borderRadius: BorderRadius.circular(22),
                  blurSigma: glass.overlayBlurSigma,
                  shadows: const [
                    BoxShadow(
                      color: Colors.black38,
                      blurRadius: 34,
                      offset: Offset(0, 14),
                    ),
                  ],
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: c.onSurfaceVar,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              focusNode: _inputFocus,
                              style: TextStyle(
                                fontSize: 14,
                                color: c.onSurface,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                hintText: '输入台号、频道名或正在播出节目...',
                                hintStyle: TextStyle(
                                  fontSize: 13.5,
                                  color: c.onSurfaceVar,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                              ),
                              onChanged: (_) =>
                                  setState(() => _selectedIndex = 0),
                              onSubmitted: (_) => _commitSelection(items),
                            ),
                          ),
                          TextButton(
                            onPressed: widget.onClose,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              backgroundColor: c.surfaceContainer,
                              foregroundColor: c.onSurfaceVar,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              'ESC',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: c.outlineVariant),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 34),
                        child: Text(
                          '没有匹配的频道',
                          style: TextStyle(
                            fontSize: 13,
                            color: c.onSurfaceVar,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(8),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final ch = items[index];
                            final selected = index == safeIdx;
                            final epg =
                                widget.controller.currentProgramFor(ch)?.title;
                            final qualities = ch.sources
                                .map((s) => s.qualityTag.isNotEmpty
                                    ? s.qualityTag
                                    : s.label)
                                .where((q) => q.isNotEmpty)
                                .take(3)
                                .join(' / ');

                            return AnimatedContainer(
                              duration: AppMotion.resolve(
                                context,
                                AppMotion.fast,
                              ),
                              curve: AppMotion.standardCurve,
                              decoration: BoxDecoration(
                                color: selected
                                    ? c.primaryContainer
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  widget.onSelect(ch);
                                  widget.onClose();
                                },
                                onHover: (hovering) {
                                  if (hovering && _selectedIndex != index) {
                                    setState(() => _selectedIndex = index);
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 28,
                                        child: Text(
                                          ch.channelNumber
                                              .toString()
                                              .padLeft(2, '0'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w600,
                                            color: selected
                                                ? c.onPrimaryContainer
                                                : c.onSurfaceVar,
                                          ),
                                        ),
                                      ),
                                      ChannelLogo(
                                        name: ch.name,
                                        logoUrl: ch.logoUrl,
                                        epgIconUrl: widget.controller
                                            .epgIconFor(ch),
                                        width: 30,
                                        height: 24,
                                        borderRadius: 6,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ch.name,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: selected
                                                    ? c.onPrimaryContainer
                                                    : c.onSurface,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (epg != null && epg.isNotEmpty)
                                              Text(
                                                epg,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: selected
                                                      ? c.onPrimaryContainer
                                                          .withValues(
                                                            alpha: 0.78,
                                                          )
                                                      : c.onSurfaceVar,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        qualities.isNotEmpty
                                            ? qualities
                                            : ch.groupTitle,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: selected
                                              ? c.onPrimaryContainer
                                              : c.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            );
                          },
                        ),
                      ),
                    Divider(height: 1, color: glass.hairline),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '↑↓ 选择  ·  Enter 播放  ·  Esc 关闭',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.onSurfaceVar,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '共 ${items.length} 条结果',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.onSurfaceVar,
                            ),
                          ),
                        ],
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
    );
  }
}
