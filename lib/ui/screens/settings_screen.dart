import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/playback_state.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Performance, multi-quality display, decoding, shortcut guide, EPG cache,
/// and JSON backup settings. Supports embedded cinema hub & standalone route.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    this.embedded = false,
  });

  final bool embedded;

  Future<void> _exportBackup(BuildContext context, AppController app) async {
    final json = await app.exportBackupJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('配置已导出并复制到剪贴板'),
        content: SizedBox(
          width: 520,
          height: 280,
          child: SingleChildScrollView(
            child: SelectableText(
              json,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _importBackup(BuildContext context, AppController app) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('导入配置备份 JSON'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: ctrl,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(hintText: '粘贴导出的 JSON 内容...'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      try {
        final count = await app.importBackupJson(ctrl.text.trim());
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已导入 $count 个订阅并恢复设置')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('导入失败: $e')),
          );
        }
      }
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.settings;

    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 48),
          children: [
            const Text(
              '系统设置',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            const Text(
              '频道呈现、硬件解码、遥控器快捷键与数据备份',
              style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 20),

            // Section 1: Live & Interaction
            const _SectionHeader(icon: Icons.tune_rounded, title: '直播与交互'),
            _SettingsCard(
              children: [
                SwitchListTile(
                  title: const Text('合并同台多画质（推荐）'),
                  subtitle: const Text(
                    '开启后将 BRTV北京卫视 的 4K HDR / 4K SDR / 1080P 合并为同一频道条目，播放时按 Q 一键切换；关闭后恢复平铺独立频道',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  value: s.mergeQualityVariants,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(mergeQualityVariants: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('线路异常自动切换备用画质（推荐）'),
                  subtitle: const Text(
                    '当前画质或线路加载失败时，自动平滑尝试该频道的下一档可用画质',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  value: s.autoFailover,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(autoFailover: v)),
                ),
                const Divider(),
                _OptionRow(
                  title: '默认画面比例',
                  subtitle: s.defaultAspectRatio.displayName,
                  children: [
                    for (final mode in AspectRatioMode.values)
                      _OptionPill(
                        label: mode.displayName,
                        selected: s.defaultAspectRatio == mode,
                        onTap: () => app.updateSettings(
                          s.copyWith(defaultAspectRatio: mode),
                        ),
                      ),
                  ],
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('桌面端鼠标滚轮调音量'),
                  subtitle: const Text(
                    '播放界面滚动滚轮以 5% 步进平滑调节音量并显示浮层',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                  value: s.mouseWheelVolume,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(mouseWheelVolume: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('启动时自动恢复上次观看频道'),
                  value: s.resumeLastChannel,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(resumeLastChannel: v)),
                ),
                const Divider(),
                _OptionRow(
                  title: '界面布局形态',
                  subtitle: s.tvModeOverride == null
                      ? '自动检测 (当前: ${app.isTvMode ? "TV 大屏" : "桌面/手机自适应"})'
                      : (s.tvModeOverride! ? '强制 TV 大屏遥控布局' : '强制标准自适应布局'),
                  children: [
                    _OptionPill(
                      label: '自动',
                      selected: s.tvModeOverride == null,
                      onTap: () => app.updateSettings(
                        s.copyWith(clearTvModeOverride: true),
                      ),
                    ),
                    _OptionPill(
                      label: 'TV 大屏',
                      selected: s.tvModeOverride == true,
                      onTap: () =>
                          app.updateSettings(s.copyWith(tvModeOverride: true)),
                    ),
                    _OptionPill(
                      label: '常规',
                      selected: s.tvModeOverride == false,
                      onTap: () =>
                          app.updateSettings(s.copyWith(tvModeOverride: false)),
                    ),
                  ],
                ),
                const Divider(),
                ListTile(
                  title: const Text('默认区域适配器'),
                  trailing: DropdownButton<String>(
                    value: s.defaultRegionId,
                    underline: const SizedBox.shrink(),
                    items: RegionRegistry.all
                        .map(
                          (r) => DropdownMenuItem(
                            value: r.regionId,
                            child: Text(r.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        app.updateSettings(s.copyWith(defaultRegionId: v));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Section 2: Decoding Engine
            const _SectionHeader(
              icon: Icons.memory_rounded,
              title: '解码与画质引擎',
            ),
            _SettingsCard(
              children: [
                _OptionRow(
                  title: '硬件解码策略',
                  subtitle: s.hwdecMode.displayName,
                  children: [
                    for (final m in HwdecMode.values)
                      _OptionPill(
                        label: switch (m) {
                          HwdecMode.autoSafe => '硬解优先',
                          HwdecMode.auto => '激进硬解',
                          HwdecMode.none => '纯软解',
                        },
                        selected: s.hwdecMode == m,
                        onTap: () =>
                            app.updateSettings(s.copyWith(hwdecMode: m)),
                      ),
                  ],
                ),
                const Divider(),
                _OptionRow(
                  title: '隔行扫描反交错 (1080i)',
                  subtitle: s.deinterlaceMode.displayName,
                  children: [
                    for (final m in DeinterlaceMode.values)
                      _OptionPill(
                        label: switch (m) {
                          DeinterlaceMode.auto => '自动',
                          DeinterlaceMode.yes => '开启',
                          DeinterlaceMode.no => '关闭',
                        },
                        selected: s.deinterlaceMode == m,
                        onTap: () =>
                            app.updateSettings(s.copyWith(deinterlaceMode: m)),
                      ),
                  ],
                ),
                const Divider(),
                _OptionRow(
                  title: '直播缓冲策略',
                  subtitle: s.cacheProfile.displayName,
                  children: [
                    for (final p in PlayerCacheProfile.values)
                      _OptionPill(
                        label: switch (p) {
                          PlayerCacheProfile.lowMemory => '极速低内存',
                          PlayerCacheProfile.balanced => '均衡',
                          PlayerCacheProfile.stable => '稳定抗抖',
                        },
                        selected: s.cacheProfile == p,
                        onTap: () =>
                            app.updateSettings(s.copyWith(cacheProfile: p)),
                      ),
                  ],
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('断流自动重连'),
                  subtitle: const Text('为 libmpv 开启 HTTP / MPEG-TS 重连参数'),
                  value: s.autoReconnect,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(autoReconnect: v)),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Section 3: Shortcut Cheat Sheet
            const _SectionHeader(
              icon: Icons.keyboard_rounded,
              title: '遥控器与键盘快捷键',
            ),
            _SettingsCard(
              children: const [
                Padding(
                  padding: EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _ShortcutTile(keys: '↑ / ↓', label: '上一台 / 下一台'),
                      _ShortcutTile(keys: 'OK / ← / L', label: '双栏频道抽屉'),
                      _ShortcutTile(keys: 'Q', label: '切换画质 / 线路'),
                      _ShortcutTile(keys: 'Backspace / P', label: '返回上一个台'),
                      _ShortcutTile(keys: 'F', label: '收藏当前频道'),
                      _ShortcutTile(keys: '0 – 9', label: '台号直达'),
                      _ShortcutTile(keys: '+ / - / 滚轮', label: '调节音量'),
                      _ShortcutTile(keys: 'M', label: '静音开关'),
                      _ShortcutTile(keys: 'H / Esc', label: '返回频道墙大厅'),
                      _ShortcutTile(keys: 'I', label: '视频诊断信息'),
                      _ShortcutTile(keys: 'Space', label: '暂停 / 继续'),
                      _ShortcutTile(keys: 'F11 / Enter', label: '全屏切换'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Section 4: EPG Cache & Backup
            const _SectionHeader(
              icon: Icons.storage_rounded,
              title: 'EPG 缓存与配置备份',
            ),
            _SettingsCard(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.event_note_outlined,
                    color: AppTheme.accent,
                  ),
                  title: const Text('SQLite 节目单缓存'),
                  subtitle: Text(
                    '当前订阅已索引 ${app.epgProgramCount} 条节目（保留 ${s.epgRetentionDays} 天）',
                  ),
                  trailing: TextButton(
                    onPressed: app.clearCurrentEpg,
                    child: const Text('清空'),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.upload_rounded),
                  title: const Text('导出订阅与设置备份 (JSON)'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _exportBackup(context, app),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.download_rounded),
                  title: const Text('导入配置备份 (JSON)'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _importBackup(context, app),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (embedded) {
      return ColoredBox(color: AppTheme.bg, child: body);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('系统设置')),
      body: body,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppTheme.accent),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
          Wrap(spacing: 6, runSpacing: 6, children: children),
        ],
      ),
    );
  }
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? AppTheme.accent : AppTheme.textSecondary,
      ),
      backgroundColor: AppTheme.surface,
      selectedColor: AppTheme.accentSoft,
      side: BorderSide(color: selected ? AppTheme.accent : AppTheme.border),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({required this.keys, required this.label});

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 196,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.surfaceFocus,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppTheme.borderStrong),
            ),
            child: Text(
              keys,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.accent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
