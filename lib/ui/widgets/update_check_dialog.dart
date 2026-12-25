import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/app_update_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Triggers a manual update check and presents the result in a modal dialog.
Future<void> runManualUpdateCheck(
  BuildContext context,
  AppController app,
) async {
  if (app.isCheckingUpdate) return;
  final result = await app.checkForUpdate();
  if (!context.mounted) return;
  await showUpdateResultDialog(context, app, result);
}

/// Opens [url] in the system browser, falling back to copying it to clipboard.
Future<void> openUrlWithFallback(
  BuildContext context,
  String url, {
  String copiedMessage = '未检测到可用浏览器，已复制链接到剪贴板',
}) async {
  final opened = await PlatformBridge.openUrl(url);
  if (opened || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: url));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(copiedMessage)),
  );
}

/// Displays the outcome of a manual update check.
Future<void> showUpdateResultDialog(
  BuildContext context,
  AppController app,
  AppUpdateCheckResult result,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _UpdateResultDialog(
      app: app,
      result: result,
      hostContext: context,
    ),
  );
}

class _UpdateResultDialog extends StatefulWidget {
  const _UpdateResultDialog({
    required this.app,
    required this.result,
    required this.hostContext,
  });

  final AppController app;
  final AppUpdateCheckResult result;
  final BuildContext hostContext;

  @override
  State<_UpdateResultDialog> createState() => _UpdateResultDialogState();
}

class _UpdateResultDialogState extends State<_UpdateResultDialog> {
  bool _copied = false;

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final result = widget.result;

    switch (result.status) {
      case UpdateCheckStatus.updateAvailable:
        final asset = result.recommendedAsset;
        final releasePageUrl =
            (result.releasePageUrl?.trim().isNotEmpty ?? false)
                ? result.releasePageUrl!.trim()
                : AppUpdateService.releasesPageUrl;
        final copyTarget = asset?.downloadUrl ?? releasePageUrl;

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.system_update_rounded, color: c.primary, size: 22),
              const SizedBox(width: 10),
              const Text('发现新版本'),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _VersionChip(
                      label: app.appVersion.displayVersion,
                      background: c.surfaceContainer,
                      foreground: c.onSurfaceVar,
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: c.onSurfaceVar,
                    ),
                    _VersionChip(
                      label: result.displayLatestVersion,
                      background: c.primaryContainer,
                      foreground: c.onPrimaryContainer,
                      bold: true,
                    ),
                    if (result.publishedAt != null)
                      Text(
                        _formatDate(result.publishedAt!),
                        style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                      ),
                  ],
                ),
                if (asset != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.surfaceContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '推荐安装包',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: c.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          asset.name,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontFamily: 'monospace',
                            color: c.onSurface,
                          ),
                        ),
                        if (asset.formattedSize.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            asset.formattedSize,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.onSurfaceVar,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (result.releaseNotes.trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    '更新内容',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          result.releaseNotes.trim(),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: c.onSurfaceVar,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后再说'),
            ),
            TextButton(
              onPressed: () => unawaited(_copyLink(copyTarget)),
              child: Text(_copied ? '已复制' : '复制链接'),
            ),
            if (asset != null && releasePageUrl.isNotEmpty) ...[
              OutlinedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(
                    openUrlWithFallback(widget.hostContext, releasePageUrl),
                  );
                },
                child: const Text('发布页'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.download_rounded, size: 17),
                label: const Text('下载更新'),
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(
                    openUrlWithFallback(widget.hostContext, asset.downloadUrl),
                  );
                },
              ),
            ] else
              FilledButton.icon(
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('前往发布页'),
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(
                    openUrlWithFallback(widget.hostContext, releasePageUrl),
                  );
                },
              ),
          ],
        );

      case UpdateCheckStatus.upToDate:
        final aheadText = result.isAheadOfLatest &&
                result.displayLatestVersion.isNotEmpty
            ? '当前版本 ${app.appVersion.displayVersion} 高于 GitHub 最新发行版 (${result.displayLatestVersion})。'
            : '当前安装的 LanTV ${app.appVersion.displayVersion} 已是最新稳定版本。';

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, color: c.online, size: 22),
              const SizedBox(width: 10),
              const Text('已是最新版本'),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(
              aheadText,
              style: TextStyle(fontSize: 13.5, height: 1.5, color: c.onSurfaceVar),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        );

      case UpdateCheckStatus.error:
        final detail = result.errorMessage.trim().isNotEmpty
            ? result.errorMessage.trim()
            : '检查更新失败，请稍后重试。';

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.cloud_off_rounded, color: c.live, size: 22),
              const SizedBox(width: 10),
              const Text('检查更新失败'),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              '$detail\n你也可以手动访问 GitHub Releases 页面查看最新版本。',
              style: TextStyle(fontSize: 13.5, height: 1.5, color: c.onSurfaceVar),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
            OutlinedButton(
              onPressed: () {
                Navigator.of(context).pop();
                unawaited(
                  openUrlWithFallback(
                    widget.hostContext,
                    AppUpdateService.releasesPageUrl,
                  ),
                );
              },
              child: const Text('前往发布页'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                if (widget.hostContext.mounted) {
                  unawaited(runManualUpdateCheck(widget.hostContext, app));
                }
              },
              child: const Text('重试'),
            ),
          ],
        );
    }
  }
}

class _VersionChip extends StatelessWidget {
  const _VersionChip({
    required this.label,
    required this.background,
    required this.foreground,
    this.bold = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontFamily: 'monospace',
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: foreground,
        ),
      ),
    );
  }
}
