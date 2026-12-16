import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';

/// Feature-grouped notification & reminder preferences for Tablejo.
class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final prefs = state.notificationPrefs;
    final skin = context.skin;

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
