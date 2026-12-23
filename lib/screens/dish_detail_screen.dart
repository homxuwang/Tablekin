import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import 'dish_form_screen.dart';
import 'food_memories_screen.dart';
import 'menu_screen.dart';

class DishDetailScreen extends StatefulWidget {
  final int dishId;
  final bool canEdit;

  const DishDetailScreen({
    super.key,
    required this.dishId,
    this.canEdit = false,
  });

  @override
  State<DishDetailScreen> createState() => _DishDetailScreenState();
}

class _DishDetailScreenState extends State<DishDetailScreen> {
  Dish? _dish;
  DishReactionSummary? _reactions;
  DishStoryBundle? _storyBundle;
  Map<String, String> _signedUrls = {};
  bool _loading = true;
  bool _togglingReaction = false;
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
      final dish = await backend.fetchDish(widget.dishId);
      DishReactionSummary? reactions;
      try {
        reactions = await backend.fetchDishReactions(widget.dishId);
      } catch (_) {}
      DishStoryBundle? storyBundle;
      try {
        storyBundle = await backend.fetchDishStory(widget.dishId);
      } catch (_) {}
      final allPaths = <String>[
        if (dish != null) ...dish.allImages,
        if (storyBundle != null) ...storyBundle.photoPaths,
      ];
      Map<String, String> urls = {};
      if (allPaths.isNotEmpty) {
        urls = await backend.signImageUrls(allPaths);
      }
      if (!mounted) return;
      setState(() {
        _dish = dish;
        _reactions = reactions;
        _storyBundle = storyBundle;
        _signedUrls = urls;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleReaction(String kind) async {
    if (_togglingReaction) return;
    setState(() => _togglingReaction = true);
    try {
      final updated = await AppStateScope.read(context).backend.toggleDishReaction(widget.dishId, kind);
      if (mounted) setState(() => _reactions = updated);
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _togglingReaction = false);
    }
  }

  Future<void> _editDishStory() async {
    final ctrl = TextEditingController(text: _storyBundle?.story ?? _dish?.story ?? '');
    final updatedText = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('写下这道菜的故事与心得'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            maxLines: 4,
            placeholder: '比如：火候小窍门、这道菜背后的记忆...',
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (updatedText == null || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateDishStory(widget.dishId, updatedText);
      if (mounted) {
        showAppToast(context, '菜品故事已保存');
        _load();
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Widget _reactionChip(String kind, String emoji, String label, Color accentColor) {
    final skin = context.skin;
    final active = _reactions?.isActive(kind) == true;
    final count = _reactions?.countOf(kind) ?? 0;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        _toggleReaction(kind);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? accentColor.withValues(alpha: skin.isDark ? 0.24 : 0.14)
              : skin.surfaceColor.withValues(alpha: skin.isDark ? 0.85 : 0.78),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? accentColor.withValues(alpha: 0.45)
                : skin.cardBorderColor,
            width: 0.9,
          ),
        ),
        child: Text(
          count > 0 ? '$emoji $label $count' : '$emoji $label',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? accentColor : skin.inkColor,
          ),
        ),
      ),
    );
  }

  Widget _metricColumn(String label, String value, String unit, Color inkColor, Color mutedColor) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: mutedColor,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: inkColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: mutedColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dish = _dish;
    final skin = context.skin;
    final recipeVisible = widget.canEdit || (dish?.isRecipePublic == true);
    final aura = resolveDishAuraStyle(dish?.name, dish?.tags ?? const []);
    final isFav = _reactions?.isActive('favorite') == true;
    final totalReactions = _reactions == null
        ? 0
        : _reactions!.counts.values.fold<int>(0, (sum, v) => sum + v);
    final imageUrls = dish == null
        ? const <String>[]
        : dish.allImages
            .map((p) => _signedUrls[p])
            .whereType<String>()
            .where((u) => u.isNotEmpty)
            .toList();
    final storyText = (_storyBundle?.story.isNotEmpty == true)
        ? _storyBundle!.story
        : (dish?.story ?? '');

    final topBar = AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Center(
          child: CircleIconButton(
            icon: CupertinoIcons.back,
            bg: skin.surfaceColor.withValues(alpha: 0.85),
            iconColor: skin.inkColor,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      actions: [
        if (dish != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: CircleIconButton(
              icon: isFav ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              bg: skin.surfaceColor.withValues(alpha: 0.85),
              iconColor: isFav ? AppColors.danger : skin.inkColor,
              semanticLabel: '收藏',
              onTap: () {
                HapticFeedback.selectionClick();
                _toggleReaction('favorite');
              },
            ),
          ),
        if (widget.canEdit && dish != null)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: CircleIconButton(
              icon: CupertinoIcons.pencil,
              bg: skin.surfaceColor.withValues(alpha: 0.85),
              iconColor: skin.inkColor,
              semanticLabel: '编辑',
              onTap: () async {
                final res = await pushCupertino(
                  context,
                  DishFormScreen(kitchenId: dish.kitchenId, existing: dish),
                );
                if (!context.mounted) return;
                if (res == 'deleted') {
                  Navigator.of(context).pop('deleted');
                } else if (res != null) {
                  _load();
                }
              },
            ),
          )
        else
          const SizedBox(width: 8),
      ],
    );

    final bodyContent = _loading
        ? const Center(child: CupertinoActivityIndicator())
        : _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(20), child: InfoBanner(message: _error!)))
            : dish == null
                ? const EmptyStateView(icon: CupertinoIcons.exclamationmark_circle, title: '找不到这道菜')
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      MediaQuery.of(context).padding.top + kToolbarHeight + 4,
                      20,
                      48,
                    ),
                    children: [
                      // Hero circular die-cut sticker + tilted sticky note
                      Center(
                        child: SizedBox(
                          height: 214,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              DishStickerHero(
                                imageUrls: imageUrls,
                                dishName: dish.name,
                                tags: dish.tags,
                                size: 156,
                                showHalo: true,
                                showSparkles: true,
                              ),
                              if (widget.canEdit || storyText.isNotEmpty)
                                Positioned(
                                  right: -28,
                                  bottom: 18,
                                  child: TiltedStickyNote(
                                    text: storyText,
                                    placeholder: '写点心得...',
                                    angle: 0.08,
                                    onTap: widget.canEdit ? _editDishStory : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Centered dish title & subtle status subtitle
                      Text(
                        dish.name,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: skin.inkColor,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        [
                          dish.isAvailable ? '今日可点' : '暂不做',
                          dish.isPublic ? '菜单已上架' : '仅管理者可见',
                          if (dish.isSignature) '招牌',
                        ].join(' · '),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: skin.mutedInkColor,
                        ),
                      ),
                      if (dish.description.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            dish.description,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: skin.secondaryInkColor,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                      if (dish.tags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          runSpacing: 6,
                          children: dish.tags
                              .map(
                                (t) => SmallTag(
                                  label: '# $t',
                                  bg: skin.surfaceColor.withValues(alpha: skin.isDark ? 0.8 : 0.72),
                                  fg: skin.secondaryInkColor,
                                ),
                              )
                              .toList(),
                        ),
                      ],

                      // Minimalist 3-column typographic metrics row (nosh nutrition-grid rhythm)
                      const SizedBox(height: 22),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            _metricColumn(
                              '制作次数',
                              '${_storyBundle?.cookedOrderCount ?? 0}',
                              '次',
                              skin.inkColor,
                              skin.mutedInkColor,
                            ),
                            Container(
                              width: 0.7,
                              height: 28,
                              color: skin.cardBorderColor.withValues(alpha: 0.8),
                            ),
                            _metricColumn(
                              '美食回忆',
                              '${_storyBundle?.memoryCount ?? 0}',
                              '篇',
                              skin.inkColor,
                              skin.mutedInkColor,
                            ),
                            Container(
                              width: 0.7,
                              height: 28,
                              color: skin.cardBorderColor.withValues(alpha: 0.8),
                            ),
                            _metricColumn(
                              '收到喜欢',
                              '$totalReactions',
                              '次',
                              skin.inkColor,
                              skin.mutedInkColor,
                            ),
                          ],
                        ),
                      ),

                      // Airy reaction pills row
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _reactionChip('like', '👍', '点赞', aura.accent),
                          _reactionChip('favorite', '🔖', '收藏', aura.accent),
                          _reactionChip('yummy', '🤤', '太香了', aura.accent),
                          _reactionChip('want', '🥢', '想吃', aura.accent),
                        ],
                      ),

                      // Translucent "tips" notebook card for recipe & cooking steps
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: skin.surfaceColor.withValues(alpha: skin.isDark ? 0.88 : 0.86),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: skin.cardBorderColor.withValues(alpha: 0.9),
                            width: 0.9,
                          ),
                          boxShadow: skin.isDark
                              ? const []
                              : const [
                                  BoxShadow(
                                    color: Color(0x08141413),
                                    blurRadius: 16,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'tips',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: aura.accent,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '做法与菜谱',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: skin.secondaryInkColor,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  dish.isRecipePublic ? '食客可见' : '仅主厨可见',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: skin.mutedInkColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            dish.recipe.isNotEmpty && recipeVisible
                                ? Text(
                                    dish.recipe,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.75,
                                      color: skin.inkColor,
                                    ),
                                  )
                                : Text(
                                    dish.recipe.isNotEmpty ? '这道菜的菜谱暂未公开' : '还没有写菜谱步骤',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: skin.mutedInkColor,
                                    ),
                                  ),
                          ],
                        ),
                      ),

                      // Dish story, cooking history & memory entries
                      SectionHeader(
                        title: '菜品故事与制作记录',
                        trailing: widget.canEdit
                            ? GestureDetector(
                                onTap: _editDishStory,
                                child: Text(
                                  storyText.isNotEmpty ? '编辑心得' : '写故事',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: aura.accent,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      AppCard(
                        radius: 20,
                        color: skin.surfaceColor.withValues(alpha: skin.isDark ? 0.88 : 0.90),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                SmallTag(
                                  label: '已完成制作 ${_storyBundle?.cookedOrderCount ?? 0} 次',
                                  bg: AppColors.amberSoft,
                                  fg: AppColors.amber,
                                ),
                                SmallTag(
                                  label: '美食回忆 ${_storyBundle?.memoryCount ?? 0} 篇',
                                  bg: AppColors.oliveSoft,
                                  fg: AppColors.olive,
                                ),
                                if (_storyBundle?.lastCookedDate != null)
                                  SmallTag(
                                    label: '最近 ${_storyBundle!.lastCookedDate}',
                                    bg: skin.surfaceSoftColor,
                                    fg: skin.secondaryInkColor,
                                  ),
                              ],
                            ),
                            if (storyText.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                storyText,
                                style: TextStyle(fontSize: 14, height: 1.6, color: skin.inkColor),
                              ),
                            ] else ...[
                              const SizedBox(height: 8),
                              Text(
                                widget.canEdit
                                    ? '记录一下这道菜的来历、调味心得或难忘瞬间吧。'
                                    : '主厨还没有写下这道菜背后的故事。',
                                style: TextStyle(fontSize: 13, color: skin.mutedInkColor),
                              ),
                            ],
                            if (_storyBundle != null && _storyBundle!.photoPaths.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 64,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _storyBundle!.photoPaths.length,
                                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                                  itemBuilder: (_, idx) => ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: AppImage(
                                      source: _signedUrls[_storyBundle!.photoPaths[idx]],
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                      fallback: Container(
                                        width: 64,
                                        height: 64,
                                        color: skin.surfaceSoftColor,
                                        alignment: Alignment.center,
                                        child: Icon(CupertinoIcons.photo, size: 18, color: skin.mutedInkColor),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (_storyBundle != null && _storyBundle!.history.isNotEmpty) ...[
                              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider()),
                              for (var i = 0; i < _storyBundle!.history.take(5).length; i++) ...[
                                if (i > 0) const SizedBox(height: 8),
                                GestureDetector(
                                  onTap: () => pushCupertino(
                                    context,
                                    FoodMemoryDetailScreen(memoryId: _storyBundle!.history[i].memoryId),
                                  ),
                                  child: Row(
                                    children: [
                                      SmallTag(
                                        label: _storyBundle!.history[i].memoryDate,
                                        bg: skin.surfaceSoftColor,
                                        fg: skin.secondaryInkColor,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _storyBundle!.history[i].title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Icon(CupertinoIcons.chevron_right, size: 13, color: skin.mutedInkColor),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (widget.canEdit)
                        PrimaryPillButton(
                          label: '编辑这道菜',
                          onPressed: () async {
                            final res = await pushCupertino(
                              context,
                              DishFormScreen(kitchenId: dish.kitchenId, existing: dish),
                            );
                            if (!context.mounted) return;
                            if (res == 'deleted') {
                              Navigator.of(context).pop('deleted');
                            } else if (res != null) {
                              _load();
                            }
                          },
                        )
                      else
                        GhostPillButton(
                          label: '去这个厨房点菜',
                          onPressed: () => pushCupertino(context, MenuScreen(kitchenId: dish.kitchenId)),
                        ),
                    ],
                  );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: topBar,
      body: dish == null
          ? bodyContent
          : DishAuraBackdrop(
              style: aura,
              child: bodyContent,
            ),
    );
  }
}
