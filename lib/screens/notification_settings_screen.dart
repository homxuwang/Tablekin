import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../services/push_notification_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';

/// Feature-grouped notification & reminder preferences for Tablejo,
/// including iOS system push (APNs) permission & registration controls.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  final _push = PushNotificationService.instance;
  bool _requestingPush = false;

  @override
  void initState() {
    super.initState();
    _push.addListener(_onPushChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _push.refreshStatus();
    });
  }

  @override
  void dispose() {
    _push.removeListener(_onPushChanged);
    super.dispose();
  }

  void _onPushChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _enableSystemPush() async {
    if (_requestingPush) return;
    setState(() => _requestingPush = true);
    try {
      final state = AppStateScope.read(context);
      _push.bindBackend(state.backend, syncEnabled: state.notificationPrefs.masterEnabled);
      if (_push.status == PushPermissionStatus.denied) {
        await _push.openSystemSettings();
        return;
      }
      final next = await _push.requestPermissionAndRegister();
      if (!mounted) return;
      if (next.isGranted) {
        showAppToast(context, '已开启系统推送通知');
      } else if (next == PushPermissionStatus.denied) {
        showAppToast(context, '请在 iPhone 设置中开启通知权限');
      }
    } finally {
      if (mounted) setState(() => _requestingPush = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final prefs = state.notificationPrefs;
    final skin = context.skin;
    final pushStatus = _push.status;

    return Scaffold(
      appBar: AppBar(title: const Text('通知与提醒')),
      body: SkinPaperBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            AppCard(
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: skin.accentSoftColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      prefs.masterEnabled
                          ? CupertinoIcons.bell_fill
                          : CupertinoIcons.bell_slash,
                      color: skin.accentColor,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '接收消息提醒',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          prefs.masterEnabled
                              ? '已开启 ${prefs.enabledCategoryCount} / 5 项'
                              : '已关闭全部提醒',
                          style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  CupertinoSwitch(
                    value: prefs.masterEnabled,
                    activeTrackColor: skin.switchActiveColor,
                    inactiveTrackColor: skin.switchInactiveColor,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(masterEnabled: v),
                    ),
                  ),
                ],
              ),
            ),

            if (_push.isSupported) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: pushStatus.isGranted ? skin.accentSoftColor : skin.surfaceSoftColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        CupertinoIcons.device_phone_portrait,
                        color: pushStatus.isGranted ? skin.accentColor : skin.secondaryInkColor,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '手机锁屏推送',
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pushStatus.isGranted
                                ? '已开启，亲友点单或出餐时直接提醒'
                                : pushStatus == PushPermissionStatus.denied
                                    ? '系统通知已关闭，可前往系统设置开启'
                                    : '未开启，开启后锁屏也能收到点单与开饭提醒',
                            style: TextStyle(fontSize: 12, color: skin.secondaryInkColor),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!pushStatus.isGranted)
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        minimumSize: const Size(0, 32),
                        color: skin.accentSoftColor,
                        borderRadius: BorderRadius.circular(999),
                        onPressed: _requestingPush ? null : _enableSystemPush,
                        child: Text(
                          pushStatus == PushPermissionStatus.denied ? '去设置' : '开启',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: skin.accentColor,
                          ),
                        ),
                      )
                    else
                      Icon(CupertinoIcons.checkmark_circle_fill, size: 20, color: skin.accentColor),
                  ],
                ),
              ),
            ],

            const SectionHeader(title: '厨房与点单'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  _toggleRow(
                    context,
                    icon: CupertinoIcons.tray_full,
                    title: '点单与出餐进度',
                    subtitle: '新点单、接单制作、出餐开饭与预约变更',
                    value: prefs.orderUpdates,
                    enabled: prefs.masterEnabled,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(orderUpdates: v),
                    ),
                  ),
                  const Divider(),
                  _toggleRow(
                    context,
                    icon: CupertinoIcons.cart,
                    title: '食材缺货与备菜提醒',
                    subtitle: '缺食材提醒、临期食材与备菜提示',
                    value: prefs.inventoryAlerts,
                    enabled: prefs.masterEnabled,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(inventoryAlerts: v),
                    ),
                  ),
                  const Divider(),
                  _toggleRow(
                    context,
                    icon: CupertinoIcons.sparkles,
                    title: '亲友厨房上新',
                    subtitle: '亲友厨房新增或更新菜品时显示红点',
                    value: prefs.menuUpdates,
                    enabled: prefs.masterEnabled,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(menuUpdates: v),
                    ),
                  ),
                ],
              ),
            ),

            const SectionHeader(title: '亲友与聚餐'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  _toggleRow(
                    context,
                    icon: CupertinoIcons.envelope_open,
                    title: '好友与请客邀请',
                    subtitle: '好友申请、请客邀请函、许愿回复与新成员加入',
                    value: prefs.socialInvites,
                    enabled: prefs.masterEnabled,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(socialInvites: v),
                    ),
                  ),
                  const Divider(),
                  _toggleRow(
                    context,
                    icon: CupertinoIcons.person_3_fill,
                    title: '多人饭局与餐桌回忆',
                    subtitle: '饭局投票、带菜分工与餐桌回忆动态',
                    value: prefs.mealEventsAndMemories,
                    enabled: prefs.masterEnabled,
                    onChanged: (v) => state.setNotificationPrefs(
                      prefs.copyWith(mealEventsAndMemories: v),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '关闭后不再显示红点与提示条，仍可随时进入对应页面查看。',
                style: TextStyle(fontSize: 12, color: skin.mutedInkColor, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toggleRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    final skin = context.skin;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: skin.surfaceSoftColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: skin.inkColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: skin.secondaryInkColor, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            CupertinoSwitch(
              value: enabled && value,
              activeTrackColor: skin.switchActiveColor,
              inactiveTrackColor: skin.switchInactiveColor,
              onChanged: enabled ? onChanged : null,
            ),
          ],
        ),
      ),
    );
  }
}
