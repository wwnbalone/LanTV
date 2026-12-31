import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/epg_program.dart';
import '../../core/models/playback_state.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'focusable_card.dart';

/// 7-day EPG timeline drawer with catchup ("回看"), live progress indicators,
/// auto-scroll to the currently airing program, and adaptive Light/Dark or
/// fullscreen translucent overlay theming.
class EpgCatchupDrawer extends StatefulWidget {
  const EpgCatchupDrawer({
    super.key,
    required this.controller,
    this.onProgramSelected,
    this.onClose,
    this.onConfigureEpg,
    this.isEmbedded = false,
    this.darkOverlay = false,
  });

  final AppController controller;
  final ValueChanged<EpgProgram>? onProgramSelected;
  final VoidCallback? onClose;
  final VoidCallback? onConfigureEpg;
  final bool isEmbedded;
  final bool darkOverlay;

  @override
  State<EpgCatchupDrawer> createState() => _EpgCatchupDrawerState();
}

class _EpgCatchupDrawerState extends State<EpgCatchupDrawer> {
  final ScrollController _listScrollCtrl = ScrollController();
  String _lastAutoScrollSig = '';

  @override
  void dispose() {
    _listScrollCtrl.dispose();
    super.dispose();
  }

  String _fmtDateLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = day.difference(today).inDays;
    if (diff == 0) return '今天';
    if (diff == -1) return '昨天';
    if (diff == 1) return '明天';
    return '${day.month}/${day.day}';
  }

  String _fmtClock(DateTime utc) {
    final local = utc.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  void _maybeAutoScrollToLive({
    required int? channelId,
    required DateTime selectedDate,
    required List<EpgProgram> programs,
    required DateTime nowUtc,
  }) {
    if (programs.isEmpty) return;
    final sig =
        '$channelId|${selectedDate.year}-${selectedDate.month}-${selectedDate.day}|${programs.length}';
    if (sig == _lastAutoScrollSig) return;
    _lastAutoScrollSig = sig;
    final liveIdx = programs.indexWhere(
      (p) => p.statusAt(nowUtc) == ProgramStatus.live,
    );
    if (liveIdx <= 0) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_listScrollCtrl.hasClients) return;
      final pos = _listScrollCtrl.position;
      const estimatedExtent = 68.0;
      final target =
          (liveIdx * estimatedExtent - pos.viewportDimension * 0.3)
              .clamp(0.0, pos.maxScrollExtent);
      _listScrollCtrl.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final dark = widget.darkOverlay;
    final c = dark ? AppTheme.darkColors : AppTheme.colorsOf(context);
    final ch = controller.guideChannel ?? controller.playback.currentChannel;
    final days = controller.epgDayChoices;
    final programs = controller.selectedChannelPrograms;
    final activeCatchup = controller.playback.catchupProgram;
    final isCatchupMode = controller.playback.mode == PlaybackMode.catchup;
    final nowUtc = DateTime.now().toUtc();

    final fgPrimary = dark ? Colors.white : c.onSurface;
    final fgMuted = dark ? Colors.white70 : c.onSurfaceVar;
    final dividerColor =
        dark ? Colors.white.withValues(alpha: 0.12) : c.outlineVariant;
    final chipIdleBg =
        dark ? Colors.white.withValues(alpha: 0.10) : c.surfaceContainer;
    final chipSelectedBg = dark ? c.primary : c.primaryContainer;
    final chipSelectedFg = dark ? c.onPrimary : c.onPrimaryContainer;

    if (!controller.isLoadingDayEpg && programs.isNotEmpty) {
      _maybeAutoScrollToLive(
        channelId: ch?.id,
        selectedDate: controller.selectedEpgDate,
        programs: programs,
        nowUtc: nowUtc,
      );
    }

    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
          child: Row(
            children: [
              if (ch != null) ...[
                ChannelLogo(
                  name: ch.name,
                  logoUrl: ch.logoUrl,
                  epgIconUrl: controller.epgIconFor(ch),
                  width: 34,
                  height: 26,
                  borderRadius: 7,
                ),
                const SizedBox(width: 9),
              ] else ...[
                Icon(
                  Icons.event_note_rounded,
                  size: 18,
                  color: c.primary,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ch != null ? '${ch.name} · 节目单' : '节目单与回看',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: fgPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      ch == null
                          ? '请选择频道'
                          : ch.supportsCatchup
                              ? '支持 ${ch.catchupDays} 天时移回看'
                              : '纯直播频道（共 ${controller.epgProgramCount} 条索引）',
                      style: TextStyle(
                        fontSize: 11,
                        color: fgMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('epg_refresh_button'),
                tooltip: '刷新节目单',
                visualDensity: VisualDensity.compact,
                icon: controller.isSyncingEpg
                    ? SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.primary,
                        ),
                      )
                    : Icon(Icons.refresh_rounded, size: 18, color: fgMuted),
                onPressed: controller.isSyncingEpg
                    ? null
                    : () => unawaited(controller.refreshEpg(force: true)),
              ),
              if (widget.onClose != null)
                IconButton(
                  icon: Icon(Icons.close_rounded, size: 18, color: fgMuted),
                  onPressed: widget.onClose,
                  tooltip: '关闭 (Esc)',
                ),
            ],
          ),
        ),
        if (isCatchupMode && ch != null)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: dark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.history_rounded, size: 15, color: c.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '正在回看：${activeCatchup?.title ?? ''}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: fgPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(controller.playback.returnToLive()),
                  child: const Text('返回直播', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        SizedBox(
          height: 34,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final d = days[idx];
              final sel = d.year == controller.selectedEpgDate.year &&
                  d.month == controller.selectedEpgDate.month &&
                  d.day == controller.selectedEpgDate.day;
              return AnimatedContainer(
                duration: AppMotion.resolve(context, AppMotion.fast),
                curve: AppMotion.standardCurve,
                decoration: BoxDecoration(
                  color: sel ? chipSelectedBg : chipIdleBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => unawaited(controller.selectEpgDate(d)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Center(
                        child: Text(
                          _fmtDateLabel(d),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                            color: sel ? chipSelectedFg : fgMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Divider(height: 1, color: dividerColor),
        Expanded(
          child: controller.isLoadingDayEpg
              ? const Center(child: CircularProgressIndicator())
              : programs.isEmpty
                  ? _EmptyEpgNotice(
                      controller: controller,
                      hasChannel: ch != null,
                      hasAnyEpg: controller.epgProgramCount > 0,
                      isMatched: ch != null &&
                          controller.matchedEpgIdFor(ch) != null,
                      darkOverlay: dark,
                      onConfigureEpg: widget.onConfigureEpg,
                    )
                  : ListView.builder(
                      controller: _listScrollCtrl,
                      itemCount: programs.length,
                      padding: EdgeInsets.fromLTRB(
                        8,
                        8,
                        8,
                        widget.isEmbedded
                            ? 8 + MediaQuery.paddingOf(context).bottom
                            : 8,
                      ),
                      itemBuilder: (context, idx) {
                        final prog = programs[idx];
                        final status = prog.statusAt(nowUtc);
                        final canCatchup = ch != null &&
                            ch.supportsCatchup &&
                            prog.isCatchupEligible(
                              nowUtc,
                              catchupDays: ch.catchupDays,
                            );
                        final isPlayingThis = activeCatchup != null &&
                            activeCatchup.startUtc == prog.startUtc &&
                            activeCatchup.epgChannelId == prog.epgChannelId;
                        final isCurrentLive =
                            status == ProgramStatus.live && activeCatchup == null;
                        final isHighlighted = isPlayingThis || isCurrentLive;

                        final rowBg = dark
                            ? Colors.white.withValues(alpha: 0.04)
                            : Colors.transparent;
                        final rowSelBg = dark
                            ? c.primary.withValues(alpha: 0.24)
                            : c.primaryContainer;
                        final rowFg = isHighlighted
                            ? (dark ? Colors.white : c.onPrimaryContainer)
                            : (status == ProgramStatus.upcoming
                                ? fgMuted
                                : fgPrimary);

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: FocusableCard(
                            autofocus: status == ProgramStatus.live &&
                                !widget.isEmbedded,
                            isSelected: isHighlighted,
                            enableScale: false,
                            borderRadius: 12,
                            backgroundColor: rowBg,
                            selectedColor: rowSelBg,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            onPressed: () {
                              if (isCurrentLive) {
                                controller.playback.returnToLive();
                                widget.onProgramSelected?.call(prog);
                              } else if (canCatchup) {
                                controller.playCatchupProgram(prog);
                                widget.onProgramSelected?.call(prog);
                              } else if (status == ProgramStatus.live) {
                                controller.playback.returnToLive();
                                widget.onProgramSelected?.call(prog);
                              }
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${_fmtClock(prog.startUtc)} - ${_fmtClock(prog.endUtc)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.w600,
                                              color: status == ProgramStatus.live
                                                  ? c.live
                                                  : (isHighlighted
                                                      ? rowFg.withValues(
                                                          alpha: 0.85,
                                                        )
                                                      : fgMuted),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            prog.title,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: isHighlighted
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: rowFg,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (prog.description.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              prog.description,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isHighlighted
                                                    ? rowFg.withValues(
                                                        alpha: 0.72,
                                                      )
                                                    : fgMuted,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _ProgramBadge(
                                      status: status,
                                      canCatchup: canCatchup,
                                      isPlayingThis: isPlayingThis,
                                      colors: c,
                                    ),
                                  ],
                                ),
                                if (status == ProgramStatus.live) ...[
                                  const SizedBox(height: 7),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: prog.progressAt(nowUtc),
                                      minHeight: 3.5,
                                      backgroundColor:
                                          dividerColor.withValues(alpha: 0.7),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        c.live,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );

    if (widget.isEmbedded) {
      return ColoredBox(
        color: dark ? Colors.transparent : c.surfaceContainer,
        child: body,
      );
    }
    return Container(
      width: 380,
      decoration: BoxDecoration(
        color: dark ? c.overlay : c.surfaceLow,
        border: Border(left: BorderSide(color: dividerColor)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 28,
            offset: Offset(-8, 0),
          ),
        ],
      ),
      child: SafeArea(child: body),
    );
  }
}

class _EmptyEpgNotice extends StatelessWidget {
  const _EmptyEpgNotice({
    required this.controller,
    required this.hasChannel,
    required this.hasAnyEpg,
    required this.isMatched,
    required this.darkOverlay,
    this.onConfigureEpg,
  });

  final AppController controller;
  final bool hasChannel;
  final bool hasAnyEpg;
  final bool isMatched;
  final bool darkOverlay;
  final VoidCallback? onConfigureEpg;

  @override
  Widget build(BuildContext context) {
    final c = darkOverlay ? AppTheme.darkColors : AppTheme.colorsOf(context);
    final fgPrimary = darkOverlay ? Colors.white : c.onSurface;
    final fgMuted = darkOverlay ? Colors.white70 : c.onSurfaceVar;

    final title = !hasChannel
        ? '暂无选中频道'
        : !hasAnyEpg
            ? '暂未加载 EPG 节目单'
            : !isMatched
                ? '该频道暂未匹配到 XMLTV 条目'
                : '当日暂无节目数据';
    final subtitle = !hasAnyEpg
        ? '点击下方按钮即可自动拉取公开节目单，或在订阅编辑中绑定自定义 XMLTV 地址。'
        : '可以尝试切换日期或点击刷新重新同步节目单。';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_note_outlined,
              size: 36,
              color: fgMuted,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: fgPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: fgMuted,
              ),
              textAlign: TextAlign.center,
            ),
            if (controller.epgWarning.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                controller.epgWarning,
                style: TextStyle(fontSize: 11, color: c.uhdGold),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: controller.isSyncingEpg
                      ? null
                      : () => unawaited(controller.refreshEpg(force: true)),
                  icon: controller.isSyncingEpg
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: Text(controller.isSyncingEpg ? '同步中…' : '立即同步节目单'),
                ),
                if (onConfigureEpg != null)
                  OutlinedButton.icon(
                    onPressed: onConfigureEpg,
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: const Text('配置 EPG 地址'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgramBadge extends StatelessWidget {
  const _ProgramBadge({
    required this.status,
    required this.canCatchup,
    required this.isPlayingThis,
    required this.colors,
  });

  final ProgramStatus status;
  final bool canCatchup;
  final bool isPlayingThis;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    if (isPlayingThis) {
      return _pill('回看中', colors.online);
    }
    switch (status) {
      case ProgramStatus.live:
        return _pill(canCatchup ? '直播/回看' : '直播中', colors.live);
      case ProgramStatus.past:
        return canCatchup
            ? _pill('回看', colors.online)
            : _pill('已结束', colors.onSurfaceVar);
      case ProgramStatus.upcoming:
        return _pill('待播', colors.onSurfaceVar);
    }
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
