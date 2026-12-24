import 'package:material_ui/material_ui.dart';

import '../../core/models/epg_program.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'focusable_card.dart';

/// 7-day EPG timeline drawer with catchup ("回看") and live progress indicators.
class EpgCatchupDrawer extends StatelessWidget {
  const EpgCatchupDrawer({
    super.key,
    required this.controller,
    this.onProgramSelected,
    this.onClose,
    this.onConfigureEpg,
    this.isEmbedded = false,
  });

  final AppController controller;
  final ValueChanged<EpgProgram>? onProgramSelected;
  final VoidCallback? onClose;
  final VoidCallback? onConfigureEpg;
  final bool isEmbedded;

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

  @override
  Widget build(BuildContext context) {
    final ch = controller.playback.currentChannel;
    final days = controller.epgDayChoices;
    final programs = controller.selectedChannelPrograms;
    final activeCatchup = controller.playback.catchupProgram;
    final nowUtc = DateTime.now().toUtc();

    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_view_day_rounded,
                size: 18,
                color: AppTheme.catchupGreen,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ch != null ? '${ch.name} · 节目单' : '节目单与回看',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      ch == null
                          ? '请选择频道'
                          : ch.supportsCatchup
                              ? '支持 ${ch.catchupDays} 天时移回看'
                              : '纯直播频道（暂无回看源）',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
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
        ),
        SizedBox(
          height: 36,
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
              return ChoiceChip(
                label: Text(_fmtDateLabel(d)),
                selected: sel,
                onSelected: (_) => controller.selectEpgDate(d),
                labelStyle: TextStyle(
                  fontSize: 12,
                  color: sel ? AppTheme.accent : AppTheme.textSecondary,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                ),
                backgroundColor: AppTheme.surfaceElevated,
                selectedColor: AppTheme.accentSoft,
                side: BorderSide(color: sel ? AppTheme.accent : AppTheme.border),
                visualDensity: VisualDensity.compact,
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        const Divider(),
        Expanded(
          child: controller.isLoadingDayEpg
              ? const Center(child: CircularProgressIndicator())
              : programs.isEmpty
                  ? _EmptyEpgNotice(
                      hasChannel: ch != null,
                      hasAnyEpg: controller.epgProgramCount > 0,
                      isMatched: ch != null &&
                          controller.matchedEpgIdFor(ch) != null,
                      onConfigureEpg: onConfigureEpg,
                    )
                  : ListView.builder(
                      itemCount: programs.length,
                      padding: const EdgeInsets.all(10),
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

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.5),
                          child: FocusableCard(
                            autofocus: status == ProgramStatus.live && !isEmbedded,
                            isSelected: isPlayingThis ||
                                (status == ProgramStatus.live &&
                                    activeCatchup == null),
                            enableScale: false,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            onPressed: () {
                              if (status == ProgramStatus.live && !canCatchup) {
                                controller.playback.returnToLive();
                                onProgramSelected?.call(prog);
                              } else if (canCatchup) {
                                controller.playCatchupProgram(prog);
                                onProgramSelected?.call(prog);
                              } else if (status == ProgramStatus.live) {
                                controller.playback.returnToLive();
                              }
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 48,
                                      child: Text(
                                        _fmtClock(prog.startUtc),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: status == ProgramStatus.live
                                              ? AppTheme.liveRed
                                              : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            prog.title,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: status ==
                                                          ProgramStatus.live ||
                                                      isPlayingThis
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: status ==
                                                      ProgramStatus.upcoming
                                                  ? AppTheme.textMuted
                                                  : AppTheme.textPrimary,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (prog.description.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              prog.description,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppTheme.textMuted,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _ProgramBadge(
                                      status: status,
                                      canCatchup: canCatchup,
                                      isPlayingThis: isPlayingThis,
                                    ),
                                  ],
                                ),
                                if (status == ProgramStatus.live) ...[
                                  const SizedBox(height: 7),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: prog.progressAt(nowUtc),
                                      minHeight: 3,
                                      backgroundColor: AppTheme.border,
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        AppTheme.liveRed,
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

    if (isEmbedded) {
      return ColoredBox(color: AppTheme.surface, child: body);
    }
    return Container(
      width: 380,
      decoration: const BoxDecoration(
        color: AppTheme.overlayBackdrop,
        border: Border(left: BorderSide(color: AppTheme.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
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
    required this.hasChannel,
    required this.hasAnyEpg,
    required this.isMatched,
    this.onConfigureEpg,
  });

  final bool hasChannel;
  final bool hasAnyEpg;
  final bool isMatched;
  final VoidCallback? onConfigureEpg;

  @override
  Widget build(BuildContext context) {
    final title = !hasChannel
        ? '暂无选中频道'
        : !hasAnyEpg
            ? '当前订阅未绑定 EPG 节目单'
            : !isMatched
                ? '该频道暂未匹配到 XMLTV 条目'
                : '当日暂无节目数据';
    final subtitle = !hasAnyEpg
        ? 'IPTV Manager v2 默认专注纯局域网稳定转发，不抓取外网 EPG；如需节目单可在订阅编辑中绑定外部 XMLTV 地址。'
        : '可以尝试切换日期或重新同步订阅。';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.event_note_outlined,
              size: 36,
              color: AppTheme.textMuted,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: AppTheme.textMuted,
              ),
              textAlign: TextAlign.center,
            ),
            if (!hasAnyEpg && onConfigureEpg != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: onConfigureEpg,
                icon: const Icon(Icons.link_rounded, size: 16),
                label: const Text('去配置 EPG 地址'),
              ),
            ],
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
  });

  final ProgramStatus status;
  final bool canCatchup;
  final bool isPlayingThis;

  @override
  Widget build(BuildContext context) {
    if (isPlayingThis) {
      return _pill('回看中', AppTheme.catchupGreen);
    }
    switch (status) {
      case ProgramStatus.live:
        return _pill(canCatchup ? '直播/回看' : '直播中', AppTheme.liveRed);
      case ProgramStatus.past:
        return canCatchup
            ? _pill('回看', AppTheme.catchupGreen)
            : _pill('已结束', AppTheme.textMuted);
      case ProgramStatus.upcoming:
        return _pill('待播', AppTheme.textMuted);
    }
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.5)),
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
