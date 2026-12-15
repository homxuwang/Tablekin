import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../services/app_logger.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';

/// On-device diagnostic log viewer with privacy guarantee, filtering, copy, share & clear.
class DiagnosticLogsScreen extends StatefulWidget {
  const DiagnosticLogsScreen({super.key});

  @override
  State<DiagnosticLogsScreen> createState() => _DiagnosticLogsScreenState();
}

class _DiagnosticLogsScreenState extends State<DiagnosticLogsScreen> {
  String _filter = 'all';

  String _exportText(AppState state) {
    final mode = state.isCloudSignedIn
        ? '云端已登录'
        : (state.isGuestMode ? '游客体验模式' : '本地演示模式');
    return AppLogger.instance.exportReport(
      modeLabel: mode,
      cacheEnabled: state.cacheEnabled,
      cachedEntries: state.cachedEntriesCount,
    );
  }

  Future<void> _copyLogs(AppState state) async {
    final report = _exportText(state);
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) showAppToast(context, '已复制脱敏诊断日志');
  }

  Future<void> _shareLogs(AppState state) async {
    final report = _exportText(state);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: report,
          subject: '一桌人 Tablejo 诊断日志（已脱敏）',
        ),
      );
    } catch (_) {
      await _copyLogs(state);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('清空本地诊断日志？'),
        content: const Text('将立即删除本机保存的全部诊断记录，此操作不会影响你的厨房或账号数据。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await AppLogger.instance.clear();
      if (mounted) showAppToast(context, '已清空本地诊断日志');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final skin = context.skin;

    return Scaffold(
      appBar: AppBar(title: const Text('本地诊断日志')),
      body: SkinPaperBackground(
        child: AnimatedBuilder(
          animation: AppLogger.instance,
          builder: (context, _) {
            final logger = AppLogger.instance;
            final all = logger.entries.reversed.toList();
            final filtered = _filter == 'all'
                ? all
                : all.where((e) => e.level.name == _filter).toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              children: [
                AppCard(
                  color: skin.accentSoftColor.withValues(alpha: 0.55),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(CupertinoIcons.shield_lefthalf_fill, size: 18, color: skin.accentColor),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '完整日志保存在本机（循环保留最近 200 条），已自动脱敏隐藏邮箱、密码与令牌，绝不记录菜谱或照片。开启「自动上报匿名错误日志」后，仅将脱敏的异常摘要匿名传至服务器排查故障（不关联账号，30 天后自动删除）。',
                          style: TextStyle(fontSize: 12.5, color: skin.inkColor, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('记录本地诊断日志', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                SizedBox(height: 2),
                                Text(
                                  '记录网络超时、重试与运行异常，便于排查故障',
                                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          CupertinoSwitch(
                            value: logger.enabled,
                            activeTrackColor: skin.switchActiveColor,
                            inactiveTrackColor: skin.switchInactiveColor,
                            onChanged: (v) => logger.setEnabled(v),
                          ),
                        ],
                      ),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
                      Opacity(
                        opacity: logger.enabled ? 1.0 : 0.45,
                        child: Row(
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('自动上报匿名错误日志', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                  SizedBox(height: 2),
                                  Text(
                                    '仅上报脱敏报错摘要与状态码，不关联账号，30 天自动清理',
                                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            CupertinoSwitch(
                              value: logger.enabled && logger.autoReportErrors,
                              activeTrackColor: skin.switchActiveColor,
                              inactiveTrackColor: skin.switchInactiveColor,
                              onChanged: logger.enabled ? (v) => logger.setAutoReportErrors(v) : null,
                            ),
                          ],
                        ),
                      ),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
                      Row(
                        children: [
                          Expanded(
                            child: CupertinoButton(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              color: skin.primaryButtonBg,
                              borderRadius: BorderRadius.circular(12),
                              onPressed: () => _copyLogs(state),
                              child: Text(
                                '复制脱敏日志',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: skin.primaryButtonFg,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            color: skin.surfaceSoftColor,
                            borderRadius: BorderRadius.circular(12),
                            onPressed: () => _shareLogs(state),
                            child: Text(
                              '分享',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: skin.inkColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            color: skin.surfaceSoftColor,
                            borderRadius: BorderRadius.circular(12),
                            onPressed: logger.count == 0 ? null : _confirmClear,
                            child: Text(
                              '清空',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: logger.count == 0 ? skin.mutedInkColor : AppColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<String>(
                    backgroundColor: skin.segmentedTrackColor,
                    thumbColor: skin.segmentedThumbColor,
                    groupValue: _filter,
                    children: {
                      'all': Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('全部 (${all.length})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      'error': const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('错误', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      'warn': const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('警告', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      'info': const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('信息', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => _filter = v);
                    },
                  ),
                ),

                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  AppCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          '暂无符合条件的诊断日志',
                          style: TextStyle(fontSize: 13.5, color: skin.mutedInkColor),
                        ),
                      ),
                    ),
                  )
                else
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Column(
                      children: [
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0) const Divider(height: 14),
                          _logItem(context, filtered[i]),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _logItem(BuildContext context, AppLogEntry entry) {
    final skin = context.skin;
    final Color levelColor = switch (entry.level) {
      AppLogLevel.error => AppColors.danger,
      AppLogLevel.warn => AppColors.amber,
      AppLogLevel.info => skin.secondaryInkColor,
    };
    final t = entry.timestamp.toLocal();
    final timeStr =
        '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: levelColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry.levelLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: levelColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                entry.category,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: skin.secondaryInkColor),
              ),
              const Spacer(),
              Text(
                timeStr,
                style: TextStyle(
                  fontSize: 11,
                  color: skin.mutedInkColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            entry.message,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: skin.inkColor),
          ),
          if (entry.detail != null && entry.detail!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              entry.detail!,
              style: TextStyle(fontSize: 11.5, color: skin.secondaryInkColor, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}
