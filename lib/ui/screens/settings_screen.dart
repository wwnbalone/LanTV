import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/playback_state.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Performance, decoding, deinterlace, EPG maintenance, and JSON backup settings.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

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

    return Scaffold(
      appBar: AppBar(title: const Text('播放与性能设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _SectionHeader('解码与画质'),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('硬件解码策略'),
                  subtitle: Text(s.hwdecMode.displayName),
                  trailing: DropdownButton<HwdecMode>(
                    value: s.hwdecMode,
                    underline: const SizedBox.shrink(),
                    items: HwdecMode.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) app.updateSettings(s.copyWith(hwdecMode: v));
                    },
                  ),
                ),
                const Divider(),
                ListTile(
                  title: const Text('隔行扫描反交错 (1080i)'),
                  subtitle: Text(s.deinterlaceMode.displayName),
                  trailing: DropdownButton<DeinterlaceMode>(
                    value: s.deinterlaceMode,
                    underline: const SizedBox.shrink(),
                    items: DeinterlaceMode.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        app.updateSettings(s.copyWith(deinterlaceMode: v));
                      }
                    },
                  ),
                ),
                const Divider(),
                ListTile(
                  title: const Text('直播缓冲策略（控制内存与换台速度）'),
                  subtitle: Text(s.cacheProfile.displayName),
                  trailing: DropdownButton<PlayerCacheProfile>(
                    value: s.cacheProfile,
                    underline: const SizedBox.shrink(),
                    items: PlayerCacheProfile.values
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text(p.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        app.updateSettings(s.copyWith(cacheProfile: v));
                      }
                    },
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('断流自动重连'),
                  subtitle: const Text('为 libmpv 开启 HTTP/MPEG-TS 重连参数'),
                  value: s.autoReconnect,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(autoReconnect: v)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('启动时恢复上次播放频道'),
                  value: s.resumeLastChannel,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(resumeLastChannel: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionHeader('界面形态与区域默认'),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('界面模式'),
                  subtitle: Text(
                    s.tvModeOverride == null
                        ? '自动检测 (当前: ${app.isTvMode ? "TV 大屏" : "桌面/手机自适应"})'
                        : (s.tvModeOverride! ? '强制 TV 遥控器布局' : '强制标准自适应布局'),
                  ),
                  trailing: DropdownButton<String>(
                    value: s.tvModeOverride == null
                        ? 'auto'
                        : (s.tvModeOverride! ? 'tv' : 'normal'),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'auto', child: Text('自动')),
                      DropdownMenuItem(value: 'tv', child: Text('TV 大屏')),
                      DropdownMenuItem(value: 'normal', child: Text('常规')),
                    ],
                    onChanged: (v) {
                      if (v == 'auto') {
                        app.updateSettings(
                          s.copyWith(clearTvModeOverride: true),
                        );
                      } else {
                        app.updateSettings(
                          s.copyWith(tvModeOverride: v == 'tv'),
                        );
                      }
                    },
                  ),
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
          ),
          const SizedBox(height: 16),
          const _SectionHeader('EPG 缓存与配置备份'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.storage_rounded, color: AppTheme.accent),
                  title: const Text('SQLite 节目单缓存'),
                  subtitle: Text('当前订阅已索引 ${app.epgProgramCount} 条节目（保留 ${s.epgRetentionDays} 天）'),
                  trailing: TextButton(
                    onPressed: app.clearCurrentEpg,
                    child: const Text('清空'),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.upload_rounded),
                  title: const Text('导出订阅与设置备份 (JSON)'),
                  onTap: () => _exportBackup(context, app),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.download_rounded),
                  title: const Text('导入配置备份 (JSON)'),
                  onTap: () => _importBackup(context, app),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.accent,
        ),
      ),
    );
  }
}
