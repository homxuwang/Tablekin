import 'dart:ui' as ui;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import 'common_widgets.dart';

enum ShareCardType { kitchenIntro, todayMenu, signatureDish, kitchenInvite }

/// Opens a live-preview modal sheet to generate & share retro-bistro PNG cards
/// directly from real kitchen/menu/invite data.
Future<void> showMenuShareCardSheet(
  BuildContext context, {
  required Kitchen kitchen,
  required List<Category> categories,
  required List<Dish> dishes,
  Map<String, String> signedUrls = const {},
  KitchenInviteLink? activeGuestInvite,
  Dish? initialDish,
  ShareCardType initialType = ShareCardType.kitchenIntro,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ShareCardSheet(
      kitchen: kitchen,
      categories: categories,
      dishes: dishes,
      signedUrls: signedUrls,
      activeGuestInvite: activeGuestInvite,
      initialDish: initialDish,
      initialType: initialType,
    ),
  );
}

class _ShareCardSheet extends StatefulWidget {
  final Kitchen kitchen;
  final List<Category> categories;
  final List<Dish> dishes;
  final Map<String, String> signedUrls;
  final KitchenInviteLink? activeGuestInvite;
  final Dish? initialDish;
  final ShareCardType initialType;

  const _ShareCardSheet({
    required this.kitchen,
    required this.categories,
    required this.dishes,
    required this.signedUrls,
    this.activeGuestInvite,
    this.initialDish,
    required this.initialType,
  });

  @override
  State<_ShareCardSheet> createState() => _ShareCardSheetState();
}

class _ShareCardSheetState extends State<_ShareCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  late ShareCardType _type;
  Dish? _selectedDish;
  bool _includeInviteInfo = true;
  bool _includeChefStory = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _includeInviteInfo = widget.activeGuestInvite != null;
    _selectedDish = widget.initialDish ??
        widget.dishes.where((d) => d.isSignature).firstOrNull ??
        widget.dishes.firstOrNull;
  }

  Future<void> _exportAndShare() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('预览渲染中，请稍后再试');
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('图片生成失败');
      final bytes = byteData.buffer.asUint8List();

      final invite = widget.activeGuestInvite;
      final shareText = (_includeInviteInfo && invite != null)
          ? '欢迎来「${widget.kitchen.name}」点菜！${invite.shareUrl.isNotEmpty ? invite.shareUrl : '邀请码：${invite.code}'}'
          : '来看看我的私人小馆「${widget.kitchen.name}」今日菜单';

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: 'tablekin_${widget.kitchen.id}_${_type.name}.png',
              mimeType: 'image/png',
            ),
          ],
          text: shareText,
        ),
      );
    } catch (e) {
      if (mounted) showAppToast(context, '分享卡片生成失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = KitchenThemePreset.byId(widget.kitchen.themeId);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? AppColors.darkSurface : AppColors.background;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '生成分享卡片',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭', style: TextStyle(fontSize: 14)),
                    ),
                  ],
                ),
              ),
              // Card template selector
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _typeChip(ShareCardType.kitchenIntro, '厨房介绍卡'),
                    _typeChip(ShareCardType.todayMenu, '今日菜单卡'),
                    _typeChip(ShareCardType.signatureDish, '招牌单品卡'),
                    _typeChip(ShareCardType.kitchenInvite, '厨房邀请卡'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  children: [
                    if (_type == ShareCardType.signatureDish && widget.dishes.length > 1) ...[
                      SizedBox(
                        height: 34,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: widget.dishes.take(10).map((d) {
                            final active = _selectedDish?.id == d.id;
                            return GestureDetector(
                              onTap: () => setState(() => _selectedDish = d),
                              child: Container(
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: active ? AppColors.primary : AppColors.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Text(
                                  d.isSignature ? '★ ${d.name}' : d.name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: active ? Colors.white : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // Live renderable preview card
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: RepaintBoundary(
                          key: _cardKey,
                          child: _buildCardPreview(preset),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Visibility & privacy controls
                    AppCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '展示主厨介绍与小馆故事',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                                ),
                              ),
                              CupertinoSwitch(
                                value: _includeChefStory,
                                activeTrackColor: AppColors.olive,
                                onChanged: (v) => setState(() => _includeChefStory = v),
                              ),
                            ],
                          ),
                          if (widget.activeGuestInvite != null) ...[
                            const Divider(height: 14),
                            Row(
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '在卡片中展示食客邀请码与链接',
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        '关闭后仅分享菜单画面，不泄露私密入伙入口',
                                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                CupertinoSwitch(
                                  value: _includeInviteInfo,
                                  activeTrackColor: AppColors.olive,
                                  onChanged: (v) => setState(() => _includeInviteInfo = v),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    PrimaryPillButton(
                      label: '保存或分享图片卡片',
                      icon: CupertinoIcons.share,
                      loading: _exporting,
                      onPressed: _exportAndShare,
                    ),
                    if (_includeInviteInfo && widget.activeGuestInvite != null) ...[
                      const SizedBox(height: 10),
                      GhostPillButton(
                        label: '仅复制点餐链接与邀请码',
                        onPressed: () {
                          final inv = widget.activeGuestInvite!;
                          final text = inv.shareUrl.isNotEmpty
                              ? '${widget.kitchen.name} 点菜链接：${inv.shareUrl}（邀请码 ${inv.code}）'
                              : '${widget.kitchen.name} 邀请码：${inv.code}';
                          Clipboard.setData(ClipboardData(text: text));
                          showAppToast(context, '已复制分享文案');
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _typeChip(ShareCardType type, String label) {
    final active = _type == type;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _type = type);
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? AppColors.primary : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? const Color(0xFFFFFDF8) : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildCardPreview(KitchenThemePreset preset) {
    switch (_type) {
      case ShareCardType.kitchenIntro:
        return _buildKitchenIntroCard(preset);
      case ShareCardType.todayMenu:
        return _buildTodayMenuCard(preset);
      case ShareCardType.signatureDish:
        return _buildSignatureDishCard(preset);
      case ShareCardType.kitchenInvite:
        return _buildInviteCard(preset);
    }
  }

  Widget _cardFrame(KitchenThemePreset preset, {required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: preset.paper,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.primaryBorder, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x143B2A1E),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: child,
      ),
    );
  }

  Widget _cardFooter(KitchenThemePreset preset) {
    final inv = widget.activeGuestInvite;
    return Column(
      children: [
        const SizedBox(height: 14),
        Container(height: 0.8, color: AppColors.border),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '一桌人 · TABLEKIN',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: preset.ink.withValues(alpha: 0.65),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    (_includeInviteInfo && inv != null)
                        ? '邀请码 ${inv.code}${inv.shareUrl.isNotEmpty ? ' · 网页免下载点菜' : ''}'
                        : '为喜欢的人，留一双筷子',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            if (_includeInviteInfo && inv != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: preset.headerBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  inv.code,
                  style: const TextStyle(
                    color: Color(0xFFFFFDF8),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildKitchenIntroCard(KitchenThemePreset preset) {
    final coverUrl = widget.kitchen.coverPath != null
        ? widget.signedUrls[widget.kitchen.coverPath!]
        : null;
    final signatures = widget.dishes.where((d) => d.isSignature).take(3).toList();
    final showcase = signatures.isNotEmpty ? signatures : widget.dishes.take(3).toList();

    return _cardFrame(
      preset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OpenStatusBadge(status: widget.kitchen.openStatus),
              const Spacer(),
              Text(
                '${widget.dishes.where((d) => d.isAvailable).length} 道拿手菜',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: KitchenCoverBanner(
              imageUrl: coverUrl,
              name: widget.kitchen.name,
              height: 136,
              accentBg: preset.headerBg,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.kitchen.name,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: preset.ink,
              letterSpacing: -0.4,
            ),
          ),
          if (_includeChefStory && widget.kitchen.chefBio.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '主厨 · ${widget.kitchen.chefBio}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: preset.accent),
            ),
          ],
          if (_includeChefStory &&
              (widget.kitchen.story.isNotEmpty || widget.kitchen.description.isNotEmpty)) ...[
            const SizedBox(height: 8),
            Text(
              widget.kitchen.story.isNotEmpty ? widget.kitchen.story : widget.kitchen.description,
              style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.55),
            ),
          ],
          if (widget.kitchen.bookingHours.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '营业/预约：${widget.kitchen.bookingHours}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
          if (showcase.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: showcase
                  .map(
                    (d) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: preset.badgeBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        d.isSignature ? '★ ${d.name}' : d.name,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: preset.ink),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          _cardFooter(preset),
        ],
      ),
    );
  }

  Widget _buildTodayMenuCard(KitchenThemePreset preset) {
    final available = widget.dishes.where((d) => d.isAvailable).take(8).toList();
    return _cardFrame(
      preset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'TODAY’S MENU',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.6,
              color: preset.accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.kitchen.name,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: preset.ink,
            ),
          ),
          const SizedBox(height: 6),
          OpenStatusBadge(status: widget.kitchen.openStatus),
          const SizedBox(height: 14),
          Container(height: 1, color: AppColors.primaryBorder),
          const SizedBox(height: 10),
          if (available.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('主厨正在筹备今日菜单', style: TextStyle(color: AppColors.textMuted)),
            )
          else
            ...available.map(
              (d) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.isSignature ? '★' : '•',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: d.isSignature ? preset.accent : AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.name,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: preset.ink,
                            ),
                          ),
                          if (d.description.isNotEmpty)
                            Text(
                              d.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                    if (d.tags.isNotEmpty)
                      Text(
                        d.tags.first,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ),
            ),
          if (widget.dishes.where((d) => d.isAvailable).length > 8)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '… 还有更多 ${widget.dishes.where((d) => d.isAvailable).length - 8} 道好菜',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          _cardFooter(preset),
        ],
      ),
    );
  }

  Widget _buildSignatureDishCard(KitchenThemePreset preset) {
    final dish = _selectedDish;
    final imgUrl = dish?.coverImage != null ? widget.signedUrls[dish!.coverImage!] : null;
    return _cardFrame(
      preset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SignatureBadge(),
              const Spacer(),
              Text(
                widget.kitchen.name,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (dish == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: Text('还没有可展示的菜品')),
            )
          else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 176,
                width: double.infinity,
                child: AppImage(
                  source: imgUrl,
                  fit: BoxFit.cover,
                  fallback: Container(
                    color: preset.headerBg,
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          dish.initial,
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFFFDF8),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '主厨手写推荐',
                          style: TextStyle(
                            fontSize: 12,
                            color: const Color(0xFFFFFDF8).withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              dish.name,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: preset.ink),
            ),
            if (dish.description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                dish.description,
                style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.5),
              ),
            ],
            if (dish.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: dish.tags
                    .take(4)
                    .map((t) => SmallTag(label: t, bg: preset.badgeBg, fg: preset.ink))
                    .toList(),
              ),
            ],
          ],
          _cardFooter(preset),
        ],
      ),
    );
  }

  Widget _buildInviteCard(KitchenThemePreset preset) {
    final inv = widget.activeGuestInvite;
    return _cardFrame(
      preset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: preset.badgeBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '诚挚邀请 · 来我家吃饭',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: preset.ink),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.kitchen.name,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: preset.ink),
          ),
          if (_includeChefStory && widget.kitchen.chefBio.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              widget.kitchen.chefBio,
              style: TextStyle(fontSize: 13, color: preset.accent, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            widget.kitchen.story.isNotEmpty
                ? widget.kitchen.story
                : '备好了拿手菜，提前点好你爱吃的，剩下的交给我。',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.6),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
            decoration: BoxDecoration(
              color: preset.headerBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Text(
                  (_includeInviteInfo && inv != null) ? '专属食客邀请码' : '欢迎来小馆坐坐',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: const Color(0xFFFFFDF8).withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  (_includeInviteInfo && inv != null) ? inv.code : widget.kitchen.openStatusText,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: Color(0xFFFFFDF8),
                  ),
                ),
                if (_includeInviteInfo && inv != null && inv.shareUrl.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    inv.shareUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: const Color(0xFFFFFDF8).withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _cardFooter(preset),
        ],
      ),
    );
  }
}
