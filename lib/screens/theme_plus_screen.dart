import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';

class ThemePlusScreen extends StatefulWidget {
  final int? initialKitchenId;
  final bool? showPlusOverride;

  const ThemePlusScreen({super.key, this.initialKitchenId, this.showPlusOverride});

  @override
  State<ThemePlusScreen> createState() => _ThemePlusScreenState();
}

class _ThemePlusScreenState extends State<ThemePlusScreen> {
  EntitlementBundle _bundle = const EntitlementBundle();
  List<Kitchen> _ownedKitchens = [];
  int? _selectedKitchenId;
  String _previewThemeId = 'retro_bistro';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedKitchenId = widget.initialKitchenId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      final backend = state.backend;
      final bundle = await backend.fetchEntitlement();
      final kitchens = await backend.fetchMyKitchens();
      final owned = kitchens.where((k) => k.isOwner).toList();
      final targetKitchen = owned.where((k) => k.id == _selectedKitchenId).firstOrNull ?? owned.firstOrNull;
      state.trackFunnelEvent('plus_paywall_viewed');
      if (!mounted) return;
      setState(() {
        _bundle = bundle;
        _ownedKitchens = owned;
        _selectedKitchenId = targetKitchen?.id;
        _previewThemeId = targetKitchen?.themeId ?? 'retro_bistro';
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Kitchen? get _selectedKitchen =>
      _ownedKitchens.where((k) => k.id == _selectedKitchenId).firstOrNull;

  Future<void> _applySelectedTheme() async {
    final kitchen = _selectedKitchen;
    if (kitchen == null || _busy) {
      showAppToast(context, '请先创建一个自己的小馆再应用主题', isError: true);
      return;
    }
    final preset = KitchenThemePreset.byId(_previewThemeId);
    final unlocked = _bundle.entitlement.isThemeUnlocked(preset.id);
    if (!unlocked) {
      showAppToast(context, '「${preset.name}」为 Tablekin Plus 主题，请在下方解锁后应用', isError: true);
      return;
    }

    setState(() => _busy = true);
    try {
      final state = AppStateScope.read(context);
      await state.backend.updateKitchen(
        kitchen.id,
        name: kitchen.name,
        description: kitchen.description,
        isPublic: kitchen.isPublic,
        themeId: preset.id,
      );
      await state.trackFunnelEvent('theme_applied', properties: {
        'theme_id': preset.id,
        'tier': preset.isPlus ? 'plus' : 'free',
      });
      state.bumpDataVersion();
      await _load();
      if (mounted) showAppToast(context, '已将「${kitchen.name}」切换为 ${preset.name}');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _subscribeProduct(PlusProduct product) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final state = AppStateScope.read(context);
      final platform = _bundle.billingSandboxEnabled ? 'sandbox_dev' : 'apple_storekit';
      final txId = 'tk_${DateTime.now().millisecondsSinceEpoch}_${product.productId}';
      await state.backend.verifyPurchaseReceipt(
        platform: platform,
        productId: product.productId,
        transactionId: txId,
      );
      await _load();
      if (mounted) {
        showAppToast(
          context,
          _bundle.billingSandboxEnabled
              ? '已激活沙盒体验版 Tablekin Plus，6 套小馆主题与 4 倍 AI 配额已解锁！'
              : 'Tablekin Plus 已激活！',
        );
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ent = await AppStateScope.read(context).backend.restorePurchases();
      await _load();
      if (mounted) {
        showAppToast(context, ent.isPlus ? '已恢复 Tablekin Plus 权益' : '未查询到有效订阅记录');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showPlus = widget.showPlusOverride ?? AppConfig.enablePlusSubscription;
    final availableThemes = showPlus ? KitchenThemePreset.all : KitchenThemePreset.freePresets;
    final preset = KitchenThemePreset.byId(
      showPlus || !KitchenThemePreset.byId(_previewThemeId).isPlus ? _previewThemeId : 'retro_bistro',
    );
    final ent = _bundle.entitlement;
    final unlocked = ent.isThemeUnlocked(preset.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(showPlus ? '小馆主题与 Plus' : '小馆菜单主题'),
        actions: [
          if (showPlus)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 12),
              onPressed: _busy ? null : _restore,
              child: const Text('恢复购买', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
              children: [
                if (_error != null) InfoBanner(message: _error!),

                // Live interactive Theme Engine preview card (zero duplicated screens)
                const SectionHeader(title: '实时氛围预览（数据驱动主题引擎）'),
                Container(
                  decoration: BoxDecoration(
                    color: preset.paper,
                    borderRadius: BorderRadius.circular(preset.cardRadius),
                    border: Border.all(color: preset.accent.withValues(alpha: 0.25), width: 1.2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        color: preset.headerBg,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    preset.isPlus ? 'PLUS 主题' : '免费主题',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  preset.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _selectedKitchen?.name ?? '我的私人小馆',
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              preset.subtitle,
                              style: TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.8)),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '主厨招牌 · 慢炖红烧排骨',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: preset.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '为喜欢的人，留一双筷子',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: preset.ink.withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: preset.badgeBg,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '今日营业',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: preset.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Owned kitchen selector when user owns multiple kitchens
                if (_ownedKitchens.length > 1) ...[
                  const SectionHeader(title: '应用到哪个厨房'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _ownedKitchens.map((k) {
                      final on = k.id == _selectedKitchenId;
                      return GestureDetector(
                        onTap: () => setState(() {
                          _selectedKitchenId = k.id;
                          _previewThemeId = k.themeId;
                        }),
                        child: SmallTag(
                          label: k.name,
                          bg: on ? AppColors.primary : AppColors.surfaceSoft,
                          fg: on ? Colors.white : AppColors.textPrimary,
                        ),
                      );
                    }).toList(),
                  ),
                ],

                // Themes grid
                SectionHeader(
                  title: showPlus
                      ? '挑选小馆主题（3 套永久免费 · 3 套 Plus 进阶）'
                      : '挑选小馆主题（3 套永久免费）',
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.55,
                  ),
                  itemCount: availableThemes.length,
                  itemBuilder: (_, idx) {
                    final t = availableThemes[idx];
                    final selected = _previewThemeId == t.id;
                    final isUnlocked = ent.isThemeUnlocked(t.id);
                    final isCurrent = _selectedKitchen?.themeId == t.id;
                    return GestureDetector(
                      onTap: () {
                        setState(() => _previewThemeId = t.id);
                        AppStateScope.read(context).trackFunnelEvent('theme_previewed', properties: {
                          'theme_id': t.id,
                          'tier': t.isPlus ? 'plus' : 'free',
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.paper,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? t.accent : AppColors.border,
                            width: selected ? 2.0 : 0.9,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: t.headerBg,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: t.accent, width: 2),
                                  ),
                                ),
                                const Spacer(),
                                if (isCurrent)
                                  SmallTag(label: '使用中', bg: t.badgeBg, fg: t.accent)
                                else if (t.isPlus && !isUnlocked)
                                  const SmallTag(
                                    label: 'Plus',
                                    icon: CupertinoIcons.lock_fill,
                                    bg: AppColors.amberSoft,
                                    fg: AppColors.amber,
                                  )
                                else
                                  SmallTag(
                                    label: t.isPlus ? 'Plus 已解锁' : '免费',
                                    bg: t.badgeBg,
                                    fg: t.accent,
                                  ),
                              ],
                            ),
                            const Spacer(),
                            Text(
                              t.name,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: t.ink),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              t.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: t.ink.withValues(alpha: 0.65)),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 14),
                if (_selectedKitchen != null)
                  PrimaryPillButton(
                    label: unlocked ? '应用「${preset.name}」到 ${_selectedKitchen!.name}' : '解锁 Tablekin Plus 后即可应用',
                    icon: unlocked ? CupertinoIcons.paintbrush_fill : CupertinoIcons.lock_fill,
                    loading: _busy,
                    onPressed: unlocked ? _applySelectedTheme : null,
                  ),

                // Entitlement / Tablekin Plus Center (hidden in v1 until StoreKit 2 IAP is live)
                if (showPlus) ...[
                  const SectionHeader(title: 'Tablekin Plus 权益说明'),
                  AppCard(
                    color: context.skin.surfaceColor,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              ent.isPlus ? CupertinoIcons.checkmark_seal_fill : CupertinoIcons.sparkles,
                              color: ent.isPlus ? AppColors.olive : context.skin.accentColor,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ent.isPlus ? '当前身份：Tablekin Plus 会员' : '当前身份：免费版（核心功能永久免费）',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: context.skin.inkColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '我们承诺：私人厨房点菜、好友串门与许愿池、多人饭局投票协作与美食回忆录永久免费，不设付费墙。',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.skin.secondaryInkColor,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (AppConfig.enableAiMenu)
                              SmallTag(
                                label: 'AI 建菜每日 ${ent.aiDailyQuota} 次',
                                bg: AppColors.amberSoft,
                                fg: AppColors.amber,
                              ),
                            SmallTag(
                              label: '已解锁 ${ent.unlockedThemeIds.length}/6 套主题',
                              bg: AppColors.oliveSoft,
                              fg: AppColors.olive,
                            ),
                          ],
                        ),
                        if (!ent.isPlus && _bundle.products.isNotEmpty) ...[
                          const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                          for (var i = 0; i < _bundle.products.length; i++) ...[
                            if (i > 0) const Divider(height: 16),
                            Builder(
                              builder: (context) {
                                final prod = _bundle.products[i];
                                final skin = context.skin;
                                return TactilePress(
                                  semanticLabel: '${prod.name} ${prod.displayPriceCny}',
                                  onTap: _busy ? null : () => _subscribeProduct(prod),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Text(
                                                    prod.name,
                                                    style: TextStyle(
                                                      fontSize: 14.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: skin.inkColor,
                                                    ),
                                                  ),
                                                  if (prod.badge.isNotEmpty) ...[
                                                    const SizedBox(width: 6),
                                                    SmallTag(
                                                      label: prod.badge,
                                                      bg: skin.accentSoftColor,
                                                      fg: skin.accentColor,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                _bundle.billingSandboxEnabled
                                                    ? (AppConfig.enableAiMenu
                                                        ? '解锁全部 6 套主题 + AI 每日 200 次配额（沙盒体验不扣费）'
                                                        : '解锁全部 6 套主题（沙盒体验不扣费）')
                                                    : (AppConfig.enableAiMenu
                                                        ? '解锁全部 6 套主题 + AI 每日 200 次配额'
                                                        : '解锁全部 6 套主题'),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: skin.secondaryInkColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          prod.displayPriceCny,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: skin.accentColor,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
