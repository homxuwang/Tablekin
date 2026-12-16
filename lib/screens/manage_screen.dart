import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'ai_menu_wizard_screen.dart';
import 'dishes_manage_screen.dart';
import 'ingredients_screen.dart';
import 'kitchen_form_screen.dart';
import 'members_screen.dart';
import 'menu_screen.dart';
import 'prep_shopping_screen.dart';
import 'theme_plus_screen.dart';
import 'wish_pool_screen.dart';
import 'stats_screen.dart';

class ManageScreen extends StatefulWidget {
  final int kitchenId;

  const ManageScreen({super.key, required this.kitchenId});

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends State<ManageScreen> {
  Kitchen? _kitchen;
  String? _coverUrl;
  List<Category> _categories = [];
  List<Dish> _dishes = [];
  List<Ingredient> _ingredients = [];
  int _memberCount = 0;
  KitchenBadge _badge = const KitchenBadge();

  bool _loading = true;
  bool _uploadingCover = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final kitchen = await backend.fetchKitchen(widget.kitchenId);
      final cats = await backend.fetchCategories(widget.kitchenId);
      final dishes = await backend.fetchDishes(widget.kitchenId);
      final ings = await backend.fetchIngredients(widget.kitchenId);
      final members = await backend.fetchMembers(widget.kitchenId);
      final badges = await backend.fetchKitchenBadges([widget.kitchenId]);

      String? coverUrl;
      if (kitchen?.coverPath != null && kitchen!.coverPath!.isNotEmpty) {
        final signed = await backend.signImageUrls([kitchen.coverPath!]);
        coverUrl = signed[kitchen.coverPath!];
      }

      if (!mounted) return;
      setState(() {
        _kitchen = kitchen;
        _coverUrl = coverUrl;
        _categories = cats;
        _dishes = dishes;
        _ingredients = ings;
        _memberCount = members.length;
        _badge = badges[widget.kitchenId] ?? const KitchenBadge();
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeCover() async {
    final kitchen = _kitchen;
    if (kitchen == null || !kitchen.isOwner || _uploadingCover) return;
    final picked = await pickKitchenCoverSheet(
      context,
      hasExisting: kitchen.coverPath != null && kitchen.coverPath!.isNotEmpty,
    );
    if (picked == null || !mounted) return;
    setState(() => _uploadingCover = true);
    try {
      final backend = AppStateScope.read(context).backend;
      if (picked.removed) {
        await backend.updateKitchen(
          kitchen.id,
          name: kitchen.name,
          description: kitchen.description,
          isPublic: kitchen.isPublic,
          clearCover: true,
        );
        if (mounted) showAppToast(context, '已移除封面');
      } else if (picked.bytes != null) {
        final path = await backend.uploadKitchenCover(
          picked.bytes!,
          picked.filename ?? 'kitchen-cover.jpg',
        );
        await backend.updateKitchen(
          kitchen.id,
          name: kitchen.name,
          description: kitchen.description,
          isPublic: kitchen.isPublic,
          coverPath: path,
        );
        if (mounted) showAppToast(context, '封面已更新');
      }
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _switchInventoryMode() async {
    final kitchen = _kitchen;
    if (kitchen == null || !kitchen.isOwner) return;
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('选择库存管理模式'),
        message: const Text('新厨房推荐轻量模式；随时可在三种模式间切换，不丢数据。'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'light'),
            child: const Text('轻量模式 · 手动标可做/需买菜（推荐）'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'smart'),
            child: const Text('智能模式 · 食材标有/快用完/没有'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'exact'),
            child: const Text('精确模式 · 数值余量、预约预留与核销'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked == null || picked == kitchen.inventoryMode || !mounted) return;
    try {
      final updated = await AppStateScope.read(context)
          .backend
          .updateKitchenInventoryMode(kitchen.id, picked);
      if (!mounted) return;
      setState(
        () => _kitchen = updated.copyWith(
          memberId: kitchen.memberId,
          role: kitchen.role,
          myNickname: kitchen.myNickname,
          isOwner: kitchen.isOwner,
        ),
      );
      showAppToast(context, '已切换为「${updated.inventoryModeText}」');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kitchen = _kitchen;
    final lowIngs = _ingredients.where((i) => i.isLow).toList();
    final expiredIngs = _ingredients.where((i) => i.isExpired).toList();
    final soonIngs = _ingredients.where((i) => i.isExpiringSoon).toList();
    final hasIngWarn = expiredIngs.isNotEmpty || lowIngs.isNotEmpty || soonIngs.isNotEmpty;
    final ingSubtitleParts = <String>[
      '${_ingredients.length} 种食材',
      if (expiredIngs.isNotEmpty) '${expiredIngs.length} 种已过期',
      if (soonIngs.isNotEmpty) '${soonIngs.length} 种临期',
      if (lowIngs.isNotEmpty) '${lowIngs.length} 种快用完',
      if (!hasIngWarn) '余量充足',
    ];
    final hasTodo = _badge.pending > 0 || _badge.alerts > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('厨房管理'),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onPressed: () => pushCupertino(context, MenuScreen(kitchenId: widget.kitchenId)),
            child: const Text('预览', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 44),
                children: [
                  if (_error != null) InfoBanner(message: _error!),

                  // Top kitchen cover & summary
                  AppCard(
                    padding: EdgeInsets.zero,
                    radius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            KitchenCoverBanner(
                              imageUrl: _coverUrl,
                              name: kitchen?.name ?? '我的厨房',
                              height: 144,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(17.5)),
                            ),
                            if (kitchen?.isOwner == true)
                              Positioned(
                                right: 12,
                                bottom: 10,
                                child: GestureDetector(
                                  onTap: _changeCover,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                        color: Colors.black.withValues(alpha: 0.5),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_uploadingCover)
                                              const CupertinoActivityIndicator(color: Colors.white, radius: 7)
                                            else
                                              const Icon(CupertinoIcons.camera, color: Colors.white, size: 13),
                                            const SizedBox(width: 5),
                                            Text(
                                              _coverUrl != null ? '更换封面' : '上传封面',
                                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      kitchen?.name ?? '我的厨房',
                                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3),
                                    ),
                                  ),
                                  if (kitchen != null)
                                    SmallTag(
                                      label: AppConfig.enablePublicKitchens
                                          ? kitchen.scopeText
                                          : '亲友共享',
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_dishes.length} 道菜 · ${_categories.length} 个分类 · ${_ingredients.length} 种食材 · $_memberCount 位成员',
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (hasTodo) ...[
                    const SizedBox(height: 14),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: _navRow(
                        icon: CupertinoIcons.tray,
                        title: '待回复点单与缺食材',
                        subtitle: '${_badge.pending} 单待回复 · ${_badge.alerts} 条缺食材提醒',
                        highlight: true,
                        onTap: () {
                          AppStateScope.read(context).setTab(2);
                          Navigator.of(context).popUntil((r) => r.isFirst);
                        },
                      ),
                    ),
                  ],

                  // Level-2 Group 1: Menu & Ingredients
                  const SectionHeader(title: '菜品与食材'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        if (AppConfig.enableAiMenu) ...[
                          _navRow(
                            icon: CupertinoIcons.sparkles,
                            title: 'AI 极速建菜',
                            subtitle: '一句话批量建菜单 · 拍照/导图识菜 · 菜谱提取',
                            highlight: true,
                            onTap: () async {
                              final changed = await pushCupertino(
                                context,
                                AiMenuWizardScreen(
                                  kitchenId: widget.kitchenId,
                                  kitchenName: kitchen?.name,
                                ),
                              );
                              if (changed == true) _load();
                            },
                          ),
                          const Divider(indent: 56),
                        ],
                        _navRow(
                          icon: CupertinoIcons.book,
                          title: '菜品与分类',
                          subtitle: '${_dishes.length} 道菜 · ${_categories.length} 个分类 · 排序与编辑',
                          onTap: () async {
                            await pushCupertino(
                              context,
                              DishesManageScreen(kitchenId: widget.kitchenId),
                            );
                            _load();
                          },
                        ),
                        const Divider(indent: 56),
                        _navRow(
                          icon: CupertinoIcons.cube_box,
                          title: '家里食材',
                          subtitle: ingSubtitleParts.join(' · '),
                          highlight: hasIngWarn,
                          onTap: () async {
                            await pushCupertino(
                              context,
                              IngredientsScreen(kitchenId: widget.kitchenId),
                            );
                            _load();
                          },
                        ),
                        const Divider(indent: 56),
                        _navRow(
                          icon: CupertinoIcons.cart,
                          title: '智能备菜与采购清单',
                          subtitle: '今日可做推荐 · 临期优先 · 多订单合并采购',
                          onTap: () async {
                            await pushCupertino(
                              context,
                              PrepShoppingScreen(kitchenId: widget.kitchenId),
                            );
                            _load();
                          },
                        ),
                        const Divider(indent: 56),
                        _navRow(
                          icon: CupertinoIcons.slider_horizontal_3,
                          title: '库存管理模式',
                          subtitle: kitchen != null
                              ? '${kitchen.inventoryModeText} · ${kitchen.inventoryModeSubtitle}'
                              : '轻量 / 智能 / 精确三模式',
                          onTap: () {
                            if (kitchen?.isOwner == true) {
                              _switchInventoryMode();
                            } else {
                              showAppToast(context, '仅厨房主人可切换库存模式');
                            }
                          },
                        ),
                        const Divider(indent: 56),
                        _navRow(
                          icon: CupertinoIcons.sparkles,
                          title: '美食许愿池',
                          subtitle: '查看亲友点名想吃的菜，一键答应或转预约',
                          onTap: () async {
                            await pushCupertino(
                              context,
                              WishPoolScreen(
                                kitchenId: widget.kitchenId,
                                kitchenName: kitchen?.name ?? '我的小馆',
                                canManage: true,
                                existingDishes: _dishes,
                              ),
                            );
                            _load();
                          },
                        ),
                      ],
                    ),
                  ),

                  // Level-2 Group 2: Privacy, Members & Profile
                  const SectionHeader(title: '成员与资料'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _navRow(
                          icon: CupertinoIcons.person_2,
                          title: '成员与邀请',
                          subtitle: '共 $_memberCount 人 · 管理成员与邀请码',
                          onTap: () async {
                            final res = await pushCupertino(
                              context,
                              MembersScreen(kitchenId: widget.kitchenId),
                            );
                            if (res == 'left' && context.mounted) {
                              Navigator.of(context).pop();
                            } else {
                              _load();
                            }
                          },
                        ),
                        const Divider(indent: 56),
                        _navRow(
                          icon: CupertinoIcons.chart_bar,
                          title: '菜品与评分统计',
                          subtitle: '查看本厨房的点单和评价',
                          onTap: () => pushCupertino(context, StatsScreen(
                            kitchenId: widget.kitchenId, kitchenName: kitchen?.name,
                          )),
                        ),
                        const Divider(indent: 56),
                        if (kitchen?.isOwner == true) ...[
                          _navRow(
                            icon: CupertinoIcons.paintbrush,
                            title: '小馆主题与氛围',
                            subtitle: AppConfig.enablePlusSubscription
                                ? '当前：${KitchenThemePreset.byId(kitchen!.themeId).name} · 切换主题与 Plus 权益'
                                : '当前：${KitchenThemePreset.byId(kitchen!.themeId).name} · 预览并切换小馆菜单主题',
                            onTap: () async {
                              await pushCupertino(
                                context,
                                ThemePlusScreen(initialKitchenId: widget.kitchenId),
                              );
                              _load();
                            },
                          ),
                          const Divider(indent: 56),
                          _navRow(
                            icon: CupertinoIcons.slider_horizontal_3,
                            title: AppConfig.enablePublicKitchens ? '资料与可见性' : '厨房资料与设置',
                            subtitle: AppConfig.enablePublicKitchens
                                ? '${kitchen.scopeText} · 名称、简介、封面与公开/私密设置'
                                : '名称、简介、封面与备菜模式',
                            onTap: () async {
                              final res = await pushCupertino(
                                context,
                                KitchenFormScreen(existing: kitchen),
                              );
                              if (res == 'deleted' && context.mounted) {
                                Navigator.of(context).pop();
                              } else if (res != null) {
                                _load();
                              }
                            },
                          ),
                        ]
                        else
                          ListTile(
                            leading: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(CupertinoIcons.lock, color: AppColors.textSecondary, size: 17),
                            ),
                            title: Text(
                              AppConfig.enablePublicKitchens ? '可见性' : '厨房资料',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                            ),
                            subtitle: Text(
                              AppConfig.enablePublicKitchens
                                  ? '${kitchen?.scopeText ?? '私密厨房'} · 仅主厨可修改资料与可见性'
                                  : '仅主厨可修改厨房资料与设置',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _navRow({
    required IconData icon,
    required String title,
    required String subtitle,
    bool highlight = false,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: AppColors.textPrimary, size: 17),
      ),
      title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12.5,
          color: highlight ? AppColors.textPrimary : AppColors.textSecondary,
          fontWeight: highlight ? FontWeight.w500 : FontWeight.w400,
        ),
      ),
      trailing: const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
      onTap: onTap,
    );
  }
}
