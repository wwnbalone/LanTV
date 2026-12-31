import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/playback_state.dart';
import '../../core/network/app_update_service.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import '../widgets/app_brand_logo.dart';
import '../widgets/frosted_surface.dart';
import '../widgets/update_check_dialog.dart';

/// Restrained Material 3 Tonal settings screen supporting Dark & Light themes.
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
    final c = AppTheme.colorsOf(context);
    final app = context.watch<AppController>();
    final s = app.settings;

    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            40 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (!embedded) ...[
              Text(
                '系统设置',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: c.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '外观主题、画质合并、硬件解码与快捷操作',
                style: TextStyle(fontSize: 12.5, color: c.onSurfaceVar),
              ),
              const SizedBox(height: 18),
            ],

            // Section 1: Appearance & Live Experience
            const _SectionHeader(icon: Icons.palette_outlined, title: '外观与直播体验'),
            _SettingsCard(
              children: [
                _OptionRow(
                  title: '界面外观',
                  subtitle: '视频播放画布始终保持纯黑沉浸',
                  children: [
                    for (final mode in AppThemeModePref.values)
                      _OptionPill(
                        label: mode.label,
                        selected: s.themeModePref == mode,
                        onTap: () => app.updateSettings(
                          s.copyWith(themeModePref: mode),
                        ),
                      ),
                  ],
                ),
                const Divider(),
                _OptionRow(
                  title: '界面材质',
                  subtitle: '悬浮控制栏与抽屉呈现毛玻璃质感；系统开启减弱动效时自动降级为实底',
                  children: [
                    for (final mat in AppSurfaceMaterial.values)
                      _OptionPill(
                        label: mat.label,
                        selected: s.surfaceMaterial == mat,
                        onTap: () => app.updateSettings(
                          s.copyWith(surfaceMaterial: mat),
                        ),
                      ),
                  ],
                ),
                const Divider(),
                _OptionRow(
                  title: 'Material 3 主题配色',
                  subtitle: app.supportsDynamicColor
                      ? '支持 Android 12+ 壁纸动态取色与官方 M3 预设'
                      : '采用官方 ColorScheme.fromSeed HCT 算法动态生成',
                  children: [
                    for (final seed in AppColorSeed.values)
                      if (seed != AppColorSeed.dynamicWallpaper ||
                          app.supportsDynamicColor ||
                          s.colorSeed == AppColorSeed.dynamicWallpaper)
                        _OptionPill(
                          label: seed.label,
                          swatch: seed == AppColorSeed.dynamicWallpaper
                              ? (app.dynamicSeedColor ?? Color(seed.seedValue))
                              : Color(seed.seedValue),
                          selected: s.colorSeed == seed,
                          onTap: () => app.updateSettings(
                            s.copyWith(colorSeed: seed),
                          ),
                        ),
                  ],
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('TV / 全屏右上角显示实时时钟'),
                  subtitle: Text(
                    '在 Android TV 大屏与手机横屏播放时常驻显示 HH:mm',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  value: s.showTvClock,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(showTvClock: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('退到后台自动开启小窗播放 (PiP)'),
                  subtitle: Text(
                    '手机播放时切换应用或返回桌面，自动以悬浮小窗继续播放',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  value: s.autoPipOnBackground,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(autoPipOnBackground: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('合并同台多画质（推荐）'),
                  subtitle: Text(
                    '将同台 4K HDR / 4K SDR / 1080P 合并为一条目，支持行内或按 Q 一键切换',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  value: s.mergeQualityVariants,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(mergeQualityVariants: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('线路异常自动切换备用画质（推荐）'),
                  subtitle: Text(
                    '当前画质或线路加载失败时自动平滑切换至下一档可用源',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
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
                  subtitle: Text(
                    '在视频区滚动滚轮以 5% 步进调节音量',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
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
            const _SectionHeader(icon: Icons.memory_rounded, title: '解码与缓冲引擎'),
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
                  subtitle: Text(
                    '为 libmpv 开启 HTTP / MPEG-TS 重连参数',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  value: s.autoReconnect,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(autoReconnect: v)),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Section 3: Shortcuts
            const _SectionHeader(icon: Icons.keyboard_rounded, title: '快捷键与遥控器'),
            const _SettingsCard(
              children: [
                Padding(
                  padding: EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _ShortcutTile(keys: 'Ctrl+K / /', label: '桌面全局搜台'),
                      _ShortcutTile(keys: 'L', label: '收起/展开频道栏'),
                      _ShortcutTile(keys: 'E', label: '节目单与回看'),
                      _ShortcutTile(keys: '↑ / ↓', label: '上一台 / 下一台'),
                      _ShortcutTile(keys: 'TV ← / →', label: '直接切换画质'),
                      _ShortcutTile(keys: 'TV OK', label: '左双栏选台抽屉'),
                      _ShortcutTile(keys: 'Q', label: '画质与线路面板'),
                      _ShortcutTile(keys: 'Backspace / P', label: '返回上一台'),
                      _ShortcutTile(keys: 'F', label: '收藏当前频道'),
                      _ShortcutTile(keys: '0 – 9', label: '台号直达'),
                      _ShortcutTile(keys: '+ / - / 滚轮', label: '调节音量'),
                      _ShortcutTile(keys: 'M', label: '静音开关'),
                      _ShortcutTile(keys: 'I', label: '视频诊断信息'),
                      _ShortcutTile(keys: 'Space', label: '暂停 / 继续'),
                      _ShortcutTile(keys: 'Enter / F11', label: '全屏切换'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Section 4: Backup & EPG Cache
            const _SectionHeader(icon: Icons.storage_rounded, title: '缓存与配置备份'),
            _SettingsCard(
              children: [
                SwitchListTile(
                  title: const Text('内置公开节目单兜底'),
                  subtitle: Text(
                    '当订阅未提供 EPG 时，自动拉取 112114 / 51zmt / epg.pw XMLTV 节目单',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  value: s.enableBuiltinEpgFallback,
                  onChanged: (v) => app.updateSettings(
                    s.copyWith(enableBuiltinEpgFallback: v),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: Icon(Icons.event_note_outlined, color: c.primary),
                  title: const Text('SQLite 节目单缓存'),
                  subtitle: Text(
                    app.isSyncingEpg
                        ? '正在同步最新节目单…'
                        : '当前订阅已索引 ${app.epgProgramCount} 条节目（保留 ${s.epgRetentionDays} 天）',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: app.isSyncingEpg
                            ? null
                            : () => unawaited(app.refreshEpg(force: true)),
                        child: const Text('立即刷新'),
                      ),
                      TextButton(
                        onPressed: app.clearCurrentEpg,
                        child: const Text('清空'),
                      ),
                    ],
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
            const SizedBox(height: 18),

            // Section 5: About & Updates
            const _SectionHeader(icon: Icons.info_outline_rounded, title: '关于与更新'),
            _SettingsCard(
              children: [
                Builder(
                  builder: (_) {
                    final v = app.appVersion;
                    final abi = v.primaryAbi;
                    return ListTile(
                      leading: const AppBrandLogo(size: 38, borderRadius: 10),
                      title: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('LanTV'),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              v.displayVersion,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w600,
                                color: c.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        '当前版本 ${v.detailedVersion}${abi.isNotEmpty ? ' · $abi' : ''}',
                        style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                      ),
                    );
                  },
                ),
                const Divider(),
                Builder(
                  builder: (_) {
                    final last = app.lastUpdateResult;
                    final hasUpdate = last?.hasUpdate == true;
                    final isChecking = app.isCheckingUpdate;
                    final subtitleText = isChecking
                        ? '正在检查 GitHub 最新发行版…'
                        : hasUpdate
                            ? '点击查看更新内容与下载地址'
                            : last?.status == UpdateCheckStatus.upToDate
                                ? '当前已是最新版本 (${app.appVersion.displayVersion})'
                                : last?.isError == true
                                    ? last!.errorMessage
                                    : '手动检查 GitHub 最新发行版';

                    void handleTap() {
                      if (isChecking) return;
                      if (hasUpdate && last != null) {
                        unawaited(showUpdateResultDialog(context, app, last));
                      } else {
                        unawaited(runManualUpdateCheck(context, app));
                      }
                    }

                    return ListTile(
                      leading: Icon(
                        hasUpdate
                            ? Icons.new_releases_rounded
                            : Icons.system_update_outlined,
                        color: c.primary,
                      ),
                      title: Text(
                        hasUpdate && last != null
                            ? '发现新版本 ${last.displayLatestVersion}'
                            : '检查版本更新',
                      ),
                      subtitle: Text(
                        subtitleText,
                        style: TextStyle(
                          fontSize: 12,
                          color: hasUpdate ? c.primary : c.onSurfaceVar,
                        ),
                      ),
                      trailing: isChecking
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : hasUpdate
                              ? FilledButton(
                                  onPressed: handleTap,
                                  child: const Text('查看更新'),
                                )
                              : OutlinedButton(
                                  onPressed: handleTap,
                                  child: const Text('检查更新'),
                                ),
                      onTap: isChecking ? null : handleTap,
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: const Text('GitHub 发行版主页'),
                  subtitle: Text(
                    'github.com/wwnbalone/LanTV/releases',
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(
                    openUrlWithFallback(
                      context,
                      AppUpdateService.releasesPageUrl,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (embedded) {
      return ColoredBox(color: c.surface, child: body);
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
    final c = AppTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.primary),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.primary,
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
    return GlassCard(
      borderRadius: 18,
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
    final c = AppTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SizedBox(
        width: double.infinity,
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
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: c.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                ),
              ],
            ),
            Wrap(spacing: 6, runSpacing: 6, children: children),
          ],
        ),
      ),
    );
  }
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? swatch;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    return AnimatedContainer(
      duration: AppMotion.resolve(context, AppMotion.fast),
      curve: AppMotion.standardCurve,
      decoration: BoxDecoration(
        color: selected ? c.primaryContainer : c.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected
              ? c.primary.withValues(alpha: 0.28)
              : glass.hairline,
          width: 0.9,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (swatch != null) ...[
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: swatch,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? c.onPrimaryContainer.withValues(alpha: 0.45)
                          : Colors.transparent,
                      width: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? c.onPrimaryContainer : c.onSurfaceVar,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({required this.keys, required this.label});

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 192, maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: c.surfaceHigh,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              keys,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: c.primary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
