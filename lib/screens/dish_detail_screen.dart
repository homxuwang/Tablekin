import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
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
  List<DishRating> _ratings = [];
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
      final ratings = await backend.fetchDishRatings(dishId: widget.dishId);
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
        _ratings = ratings;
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

  Future<void> _openRating(Dish dish, DishRating? myExisting) async {
    final saved = await showDishRatingSheet(
      context,
      kitchenId: dish.kitchenId,
      dishId: dish.id,
      dishName: dish.name,
      existing: myExisting,
    );
    if (saved != null && mounted) {
      showAppToast(context, myExisting != null ? '评分已更新' : '已提交评分');
      _load();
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

  Widget _reactionChip(String kind, String emoji, String label) {
    final active = _reactions?.isActive(kind) == true;
    final count = _reactions?.countOf(kind) ?? 0;
    return GestureDetector(
      onTap: () => _toggleReaction(kind),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active ? AppColors.accentSoft : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? AppColors.accentBorder : AppColors.border,
          ),
        ),
        child: Text(
          count > 0 ? '$emoji $label $count' : '$emoji $label',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.accent : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final dish = _dish;
    final recipeVisible = widget.canEdit || (dish?.isRecipePublic == true);
    final myUid = state.currentUser?.id;
    final myRating = _ratings.where((r) => r.userId == myUid && r.orderId == null).firstOrNull;
    final avgScore = _ratings.isEmpty
        ? 0.0
        : _ratings.fold<int>(0, (s, r) => s + r.score) / _ratings.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(dish?.name ?? '菜品详情'),
        actions: [
          if (widget.canEdit && dish != null)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14),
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
              child: const Text('编辑', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: InfoBanner(message: _error!)))
              : dish == null
                  ? const EmptyStateView(icon: CupertinoIcons.exclamationmark_circle, title: '找不到这道菜')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 44),
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: SizedBox(
                            height: 224,
                            child: dish.allImages.isNotEmpty
                                ? PageView.builder(
                                    itemCount: dish.allImages.length,
                                    itemBuilder: (_, idx) {
                                      final url = _signedUrls[dish.allImages[idx]];
                                      return AppImage(
                                        source: url,
                                        fit: BoxFit.cover,
                                        fallback: _heroFallback(dish.name),
                                      );
                                    },
                                  )
                                : _heroFallback(dish.name),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Text(
                                      dish.name,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                  ),
                                  if (_ratings.isNotEmpty) ...[
                                    const Icon(CupertinoIcons.star_fill, size: 14, color: AppColors.textPrimary),
                                    const SizedBox(width: 4),
                                    Text(
                                      avgScore.toStringAsFixed(1),
                                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ],
                              ),
                              if (dish.description.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  dish.description,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    color: AppColors.textSecondary,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Text(
                                '${dish.isPublic ? '公开菜单' : '仅成员可见'} · ${dish.isAvailable ? '今日可点' : '暂不做'} · ${dish.isRecipePublic ? '菜谱公开' : '菜谱私密'}',
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                              ),
                              if (dish.tags.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: dish.tags.map((t) => SmallTag(label: '# $t')).toList(),
                                ),
                              ],
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _reactionChip('like', '👍', '点赞'),
                                  _reactionChip('favorite', '🔖', '收藏'),
                                  _reactionChip('yummy', '🤤', '太香了'),
                                  _reactionChip('want', '🥢', '想吃'),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SectionHeader(title: '做法与菜谱'),
                        AppCard(
                          child: dish.recipe.isNotEmpty && recipeVisible
                              ? Text(
                                  dish.recipe,
                                  style: const TextStyle(fontSize: 15, height: 1.75, color: AppColors.textPrimary),
                                )
                              : Text(
                                  dish.recipe.isNotEmpty ? '这道菜的菜谱暂未公开' : '还没有写菜谱步骤',
                                  style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                                ),
                        ),
                        // Phase 7: Dish Story, Real Cooking Stats & Memory History
                        SectionHeader(
                          title: '菜品故事与制作记录',
                          trailing: widget.canEdit
                              ? GestureDetector(
                                  onTap: _editDishStory,
                                  child: Text(
                                    (_storyBundle?.story.isNotEmpty == true) ? '编辑心得' : '写故事',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        AppCard(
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
                                      bg: AppColors.surfaceSoft,
                                      fg: AppColors.textSecondary,
                                    ),
                                ],
                              ),
                              if ((_storyBundle?.story ?? dish.story).isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _storyBundle?.story.isNotEmpty == true ? _storyBundle!.story : dish.story,
                                  style: const TextStyle(fontSize: 14, height: 1.6, color: AppColors.textPrimary),
                                ),
                              ] else ...[
                                const SizedBox(height: 8),
                                Text(
                                  widget.canEdit
                                      ? '记录一下这道菜的来历、调味心得或难忘瞬间吧。'
                                      : '主厨还没有写下这道菜背后的故事。',
                                  style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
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
                                          color: AppColors.surfaceSoft,
                                          alignment: Alignment.center,
                                          child: const Icon(CupertinoIcons.photo, size: 18, color: AppColors.textMuted),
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
                                          bg: AppColors.surfaceSoft,
                                          fg: AppColors.textSecondary,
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
                                        const Icon(CupertinoIcons.chevron_right, size: 13, color: AppColors.textMuted),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                        SectionHeader(
                          title: _ratings.isNotEmpty ? '评分与评价 · ${_ratings.length}' : '评分与评价',
                          trailing: GestureDetector(
                            onTap: () => _openRating(dish, myRating),
                            child: Text(
                              myRating != null ? '修改评分' : '写评分',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        AppCard(
                          child: _ratings.isEmpty
                              ? const Text(
                                  '还没有评分',
                                  style: TextStyle(fontSize: 14, color: AppColors.textMuted),
                                )
                              : Column(
                                  children: [
                                    for (var i = 0; i < _ratings.length; i++) ...[
                                      if (i > 0) const Divider(height: 20),
                                      _buildRatingRow(_ratings[i]),
                                    ],
                                  ],
                                ),
                        ),
                        const SizedBox(height: 22),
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
                    ),
    );
  }

  Widget _buildRatingRow(DishRating r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(r.raterName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            StarRatingBar(score: r.score, size: 13),
            const Spacer(),
            Text(
              formatMonthDay(r.createdAt),
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
        if (r.comment.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            r.comment,
            style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.4),
          ),
        ],
      ],
    );
  }

  Widget _heroFallback(String name) {
    return Container(
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF2F2F7), Color(0xFFE5E5EA)],
        ),
      ),
      child: Text(
        name,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
