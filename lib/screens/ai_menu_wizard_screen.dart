import 'dart:typed_data';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import '../widgets/sticker_art.dart';

class AiMenuWizardScreen extends StatefulWidget {
  final int kitchenId;
  final String? kitchenName;
  final int initialMode; // 0 = text, 1 = photo, 2 = recipe

  const AiMenuWizardScreen({
    super.key,
    required this.kitchenId,
    this.kitchenName,
    this.initialMode = 0,
  });

  @override
  State<AiMenuWizardScreen> createState() => _AiMenuWizardScreenState();
}

class _PickedPhoto {
  final Uint8List bytes;
  final String filename;

  const _PickedPhoto({required this.bytes, required this.filename});
}

class _EditableDraft {
  final AiDishDraft source;
  bool selected;
  bool expanded;
  bool isSignature;
  bool linkIngredients;
  final TextEditingController nameCtrl;
  final TextEditingController categoryCtrl;
  final TextEditingController descCtrl;
  final TextEditingController recipeCtrl;
  final TextEditingController tagsCtrl;
  final List<AiSuggestedIngredient> suggestedIngredients;

  _EditableDraft({
    required this.source,
    this.expanded = false,
  })  : selected = true,
        isSignature = source.isSignature,
        linkIngredients = false, // Safety default: never auto-deduct inventory without explicit opt-in
        nameCtrl = TextEditingController(text: source.name),
        categoryCtrl = TextEditingController(text: source.categoryName),
        descCtrl = TextEditingController(text: source.description),
        recipeCtrl = TextEditingController(text: source.recipe),
        tagsCtrl = TextEditingController(text: source.tags.join('、')),
        suggestedIngredients = List<AiSuggestedIngredient>.from(source.suggestedIngredients);

  List<String> parsedTags() {
    return tagsCtrl.text
        .split(RegExp(r'[,，、\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .take(8)
        .toList();
  }

  AiDraftConfirmItem toConfirmItem() {
    return AiDraftConfirmItem(
      draftId: source.id > 0 ? source.id : null,
      name: nameCtrl.text.trim(),
      categoryName: categoryCtrl.text.trim(),
      description: descCtrl.text.trim(),
      recipe: recipeCtrl.text.trim(),
      tags: parsedTags(),
      imagePaths: source.imagePaths,
      suggestedIngredients: suggestedIngredients,
      isSignature: isSignature,
      linkIngredients: linkIngredients,
    );
  }

  void dispose() {
    nameCtrl.dispose();
    categoryCtrl.dispose();
    descCtrl.dispose();
    recipeCtrl.dispose();
    tagsCtrl.dispose();
  }
}

class _AiMenuWizardScreenState extends State<AiMenuWizardScreen> {
  static const List<({String label, String prompt})> _promptTemplates = [
    (
      label: '家常下饭 5 道',
      prompt: '红烧肉、番茄炒蛋、鱼香肉丝、蒜蓉西兰花、紫菜蛋花汤，偏家常下饭',
    ),
    (
      label: '周末请客一桌菜',
      prompt: '酸菜鱼、糖醋排骨、宫保鸡丁、拍黄瓜、清蒸鲈鱼、玉米排骨汤，周末聚餐菜单',
    ),
    (
      label: '快手工作日简餐',
      prompt: '可乐鸡翅、酸辣土豆丝、辣椒炒肉、蛋炒饭，快手省事',
    ),
  ];

  late int _mode; // 0 = text, 1 = photo, 2 = recipe
  final _promptCtrl = TextEditingController();
  final _photoHintCtrl = TextEditingController();
  final _recipeTextCtrl = TextEditingController();
  final _picker = ImagePicker();

  final List<_PickedPhoto> _pickedPhotos = [];
  final List<_PickedPhoto> _recipePhotos = [];

  AiServiceStatus? _status;
  List<Category> _existingCategories = [];
  List<AiMenuBatch> _pendingBatches = [];

  AiMenuBatch? _activeBatch;
  final List<_EditableDraft> _drafts = [];
  Map<String, String> _signedUrls = {};

  bool _loadingMeta = true;
  bool _generating = false;
  bool _confirming = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode.clamp(0, 2);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMeta());
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _photoHintCtrl.dispose();
    _recipeTextCtrl.dispose();
    _clearDraftControllers();
    super.dispose();
  }

  void _clearDraftControllers() {
    for (final d in _drafts) {
      d.dispose();
    }
    _drafts.clear();
  }

  Future<void> _loadMeta() async {
    setState(() {
      _loadingMeta = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final status = await backend.fetchAiStatus();
      final cats = await backend.fetchCategories(widget.kitchenId);
      final batches = await backend.fetchAiDraftBatches(widget.kitchenId);
      if (!mounted) return;
      setState(() {
        _status = status;
        _existingCategories = cats;
        _pendingBatches = batches;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _openBatchForReview(AiMenuBatch batch) async {
    final backend = AppStateScope.read(context).backend;
    final imgPaths = batch.drafts
        .expand((d) => d.imagePaths)
        .where((p) => p.isNotEmpty)
        .toSet()
        .toList();
    Map<String, String> signed = {};
    if (imgPaths.isNotEmpty) {
      try {
        signed = await backend.signImageUrls(imgPaths);
      } catch (_) {}
    }
    if (!mounted) return;
    _clearDraftControllers();
    for (final d in batch.drafts) {
      _drafts.add(_EditableDraft(source: d, expanded: batch.drafts.length <= 2));
    }
    setState(() {
      _activeBatch = batch;
      _signedUrls = signed;
      _error = null;
    });
  }

  Future<void> _generateFromText() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty) {
      showAppToast(context, '请先输入想做的菜名或菜单想法', isError: true);
      return;
    }
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final res = await backend.generateAiTextMenu(widget.kitchenId, prompt: prompt);
      if (!mounted) return;
      setState(() {
        _status = AiServiceStatus(
          configured: _status?.configured ?? false,
          provider: res.batch.provider,
          textModel: res.batch.model,
          visionModel: _status?.visionModel ?? '',
          dailyQuota: res.dailyQuota,
          usedToday: res.usedToday,
          remainingToday: res.remainingToday,
        );
      });
      await _openBatchForReview(res.batch);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _pickSinglePhoto(ImageSource source, {required bool forRecipe}) async {
    final target = forRecipe ? _recipePhotos : _pickedPhotos;
    final limit = forRecipe ? 3 : 9;
    if (target.length >= limit) {
      showAppToast(context, '最多选择 $limit 张图片', isError: true);
      return;
    }
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1440,
        imageQuality: 84,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        target.add(_PickedPhoto(bytes: bytes, filename: picked.name));
      });
    } catch (e) {
      if (mounted) showAppToast(context, '选择图片失败：${friendlyError(e)}', isError: true);
    }
  }

  Future<void> _pickMultiPhotos({required bool forRecipe}) async {
    final target = forRecipe ? _recipePhotos : _pickedPhotos;
    final limit = forRecipe ? 3 : 9;
    final remaining = limit - target.length;
    if (remaining <= 0) {
      showAppToast(context, '最多选择 $limit 张图片', isError: true);
      return;
    }
    try {
      final picked = await _picker.pickMultiImage(
        maxWidth: 1440,
        imageQuality: 84,
      );
      if (picked.isEmpty) return;
      for (final file in picked.take(remaining)) {
        final bytes = await file.readAsBytes();
        target.add(_PickedPhoto(bytes: bytes, filename: file.name));
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showAppToast(context, '批量选图失败：${friendlyError(e)}', isError: true);
    }
  }

  Future<void> _generateFromPhotos() async {
    if (_pickedPhotos.isEmpty) {
      showAppToast(context, '请先拍照或从相册选择菜品照片', isError: true);
      return;
    }
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final uploadedPaths = <String>[];
      for (final p in _pickedPhotos) {
        final path = await backend.uploadDishImage(p.bytes, p.filename);
        uploadedPaths.add(path);
      }
      final mode = uploadedPaths.length > 1 ? 'batch_photo' : 'photo';
      final res = await backend.recognizeAiPhotos(
        widget.kitchenId,
        imagePaths: uploadedPaths,
        hint: _photoHintCtrl.text.trim(),
        mode: mode,
      );
      if (!mounted) return;
      setState(() {
        _status = AiServiceStatus(
          configured: _status?.configured ?? false,
          provider: res.batch.provider,
          textModel: _status?.textModel ?? '',
          visionModel: res.batch.model,
          dailyQuota: res.dailyQuota,
          usedToday: res.usedToday,
          remainingToday: res.remainingToday,
        );
      });
      await _openBatchForReview(res.batch);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _generateFromRecipe() async {
    final text = _recipeTextCtrl.text.trim();
    if (text.isEmpty && _recipePhotos.isEmpty) {
      showAppToast(context, '请粘贴菜谱文字或上传菜谱截图', isError: true);
      return;
    }
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final uploadedPaths = <String>[];
      for (final p in _recipePhotos) {
        final path = await backend.uploadDishImage(p.bytes, p.filename);
        uploadedPaths.add(path);
      }
      final res = await backend.recognizeAiPhotos(
        widget.kitchenId,
        imagePaths: uploadedPaths,
        mode: 'recipe_extract',
        recipeText: text,
      );
      if (!mounted) return;
      setState(() {
        _status = AiServiceStatus(
          configured: _status?.configured ?? false,
          provider: res.batch.provider,
          textModel: _status?.textModel ?? '',
          visionModel: res.batch.model,
          dailyQuota: res.dailyQuota,
          usedToday: res.usedToday,
          remainingToday: res.remainingToday,
        );
      });
      await _openBatchForReview(res.batch);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _discardActiveBatch() async {
    final batch = _activeBatch;
    if (batch == null) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('放弃这批草稿？'),
        content: const Text('放弃后不会添加任何菜品到正式菜单。'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('放弃草稿'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AppStateScope.read(context).backend.discardAiBatch(widget.kitchenId, batch.id);
      if (!mounted) return;
      _clearDraftControllers();
      setState(() => _activeBatch = null);
      await _loadMeta();
      if (mounted) showAppToast(context, '已清理草稿');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _confirmBatch() async {
    final batch = _activeBatch;
    if (batch == null || _confirming) return;

    final selected = _drafts
        .where((d) => d.selected && d.nameCtrl.text.trim().isNotEmpty)
        .map((d) => d.toConfirmItem())
        .toList();
    if (selected.isEmpty) {
      showAppToast(context, '请至少勾选一道已填写菜名的草稿', isError: true);
      return;
    }

    setState(() {
      _confirming = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      final result = await state.backend.confirmAiBatch(widget.kitchenId, batch.id, selected);
      state.bumpDataVersion();
      if (!mounted) return;
      final catTip = result.createdCategories.isNotEmpty
          ? '，新建 ${result.createdCategories.length} 个分类'
          : '';
      showAppToast(context, '已确认加入 ${result.createdDishes.length} 道菜$catTip');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  bool _isExistingCategory(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return true;
    return _existingCategories.any((c) => c.name.trim().toLowerCase() == key);
  }

  @override
  Widget build(BuildContext context) {
    final isReviewing = _activeBatch != null;
    final selectedCount = _drafts.where((d) => d.selected && d.nameCtrl.text.trim().isNotEmpty).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(isReviewing ? '审核草稿并确认' : 'AI 极速建菜'),
        actions: [
          if (isReviewing)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              onPressed: _confirming ? null : _discardActiveBatch,
              child: const Text(
                '放弃',
                style: TextStyle(color: AppColors.danger, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
      body: SkinPaperBackground(
        child: _loadingMeta
            ? const Center(child: CupertinoActivityIndicator())
            : Stack(
                children: [
                  isReviewing
                      ? _buildReviewBody(selectedCount)
                      : _buildCreateBody(),
                  if (_generating)
                    Positioned(
                      top: 14,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: context.skin.surfaceColor.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: context.skin.cardBorderColor, width: 0.9),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x14141413),
                                blurRadius: 14,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.sparkles, size: 15, color: AppColors.amber),
                              const SizedBox(width: 6),
                              Text(
                                _mode == 1 ? '正在识别菜品...' : 'AI 正在整理菜单...',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: context.skin.inkColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildCreateBody() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final status = _status;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 44),
      children: [
        // Hero intro card
        AppCard(
          color: isDark ? AppColors.darkSurface : AppColors.surface,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.accentBorder),
                ),
                child: const Icon(CupertinoIcons.sparkles, color: AppColors.accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.kitchenName != null ? '为「${widget.kitchenName}」快速建菜单' : '1 分钟搭好私房菜单',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '支持一句话批量建菜、拍照/批量导图识菜、菜谱提取。所有内容先生成草稿，经你确认后才会加入正式菜单。',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.45),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          SmallTag(
                            label: status.configured ? '云端 AI 模型已连接' : '本地智能菜谱引擎',
                            bg: status.configured ? AppColors.oliveSoft : AppColors.amberSoft,
                            fg: status.configured ? AppColors.olive : AppColors.amber,
                          ),
                          SmallTag(
                            label: '今日剩余 ${status.remainingToday}/${status.dailyQuota} 次',
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 12),
          InfoBanner(message: _error!),
        ],

        if (_pendingBatches.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            color: AppColors.amberSoft,
            border: Border.all(color: AppColors.amberBorder),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(CupertinoIcons.doc_text, size: 17, color: AppColors.amber),
                    const SizedBox(width: 6),
                    Text(
                      '你有 ${_pendingBatches.length} 批未确认的菜单草稿',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ..._pendingBatches.take(3).map(
                      (b) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${b.modeLabel} · ${b.drafts.length} 道待确认（${b.drafts.map((d) => d.name).take(3).join('、')}）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(999),
                              onPressed: () => _openBatchForReview(b),
                              child: const Text(
                                '继续审核',
                                style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<int>(
            backgroundColor: context.skin.segmentedTrackColor,
            thumbColor: context.skin.segmentedThumbColor,
            groupValue: _mode,
            children: const {
              0: Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Text('一句话建菜', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              1: Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Text('拍照/导图', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              2: Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Text('菜谱提取', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            },
            onValueChanged: (v) {
              if (v != null) setState(() => _mode = v);
            },
          ),
        ),
        const SizedBox(height: 16),

        if (_mode == 0) _buildTextModeCard(),
        if (_mode == 1) _buildPhotoModeCard(),
        if (_mode == 2) _buildRecipeModeCard(),
      ],
    );
  }

  Widget _buildTextModeCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '说出你会做或周末想做的菜',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                '用顿号、逗号或换行隔开，系统会自动归类、补充招牌标记、口味标签、描述和参考做法。',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _promptCtrl,
                maxLines: 5,
                minLines: 4,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  hintText: '例如：红烧肉、可乐鸡翅、番茄炒蛋、拍黄瓜、玉米排骨汤，偏家常下饭',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '快捷示例（点击填入）',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _promptTemplates
                    .map(
                      (tpl) => GestureDetector(
                        onTap: () => setState(() => _promptCtrl.text = tpl.prompt),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.primaryBorder),
                          ),
                          child: Text(
                            tpl.label,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        PrimaryPillButton(
          label: '生成菜单草稿',
          icon: CupertinoIcons.sparkles,
          loading: _generating,
          onPressed: _generateFromText,
        ),
      ],
    );
  }

  Widget _buildPhotoModeCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '拍照识菜 / 相册批量导图（最多 9 张）',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                '拍一道刚出锅的好菜，或从相册一次选多张美食照。每张照片都会保留为对应菜品的封面图。',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              DashedViewfinderFrame(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    if (_pickedPhotos.isEmpty) ...[
                      Icon(CupertinoIcons.camera_viewfinder, size: 36, color: context.skin.secondaryInkColor),
                      const SizedBox(height: 8),
                      Text(
                        '把刚出锅的菜放进框里，或批量导入相册美食照',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: context.skin.secondaryInkColor),
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      SizedBox(
                        height: 92,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _pickedPhotos.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (_, idx) {
                            final p = _pickedPhotos[idx];
                            return Stack(
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: Colors.white, width: 3),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x18141413),
                                        blurRadius: 8,
                                        offset: Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: Image.memory(
                                      p.bytes,
                                      width: 82,
                                      height: 82,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: GestureDetector(
                                    onTap: () => setState(() => _pickedPhotos.removeAt(idx)),
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: const BoxDecoration(
                                        color: Colors.black54,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(CupertinoIcons.xmark, size: 13, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: GhostPillButton(
                            onPressed: _generating
                                ? null
                                : () => _pickSinglePhoto(ImageSource.camera, forRecipe: false),
                            icon: CupertinoIcons.camera,
                            label: '拍一张',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GhostPillButton(
                            onPressed: _generating ? null : () => _pickMultiPhotos(forRecipe: false),
                            icon: CupertinoIcons.photo_on_rectangle,
                            label: '相册批量选',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _photoHintCtrl,
                decoration: const InputDecoration(
                  labelText: '可选补充说明（菜名或口味提示）',
                  hintText: '例如：红烧肉、清蒸鲈鱼（按选图顺序，可留空）',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        PrimaryPillButton(
          label: _pickedPhotos.isEmpty
              ? '上传并识别菜品'
              : '上传并识别 ${_pickedPhotos.length} 张菜品照',
          icon: CupertinoIcons.wand_stars,
          loading: _generating,
          onPressed: _generateFromPhotos,
        ),
      ],
    );
  }

  Widget _buildRecipeModeCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '粘贴菜谱文字 / 菜谱截图提取',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                '把备忘录、聊天记录里的菜谱粘贴进来，自动拆解菜名、用料清单与分步做法。',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _recipeTextCtrl,
                maxLines: 7,
                minLines: 5,
                decoration: const InputDecoration(
                  hintText: '菜名：蒜蓉粉丝虾\n用料：大虾 10只、粉丝 1把、大蒜 1头\n步骤：\n1. 粉丝泡软铺盘底\n2. 铺上大虾和炒香蒜蓉\n3. 水开上锅蒸 6 分钟',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _generating ? null : () => _pickMultiPhotos(forRecipe: true),
                icon: const Icon(CupertinoIcons.photo, size: 17),
                label: Text(
                  _recipePhotos.isEmpty
                      ? '附带菜谱截图（可选，最多 3 张）'
                      : '已选 ${_recipePhotos.length} 张截图（点击继续添加）',
                ),
              ),
              if (_recipePhotos.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _recipePhotos.asMap().entries.map((entry) {
                    return Chip(
                      label: Text('截图 ${entry.key + 1}', style: const TextStyle(fontSize: 12)),
                      onDeleted: () => setState(() => _recipePhotos.removeAt(entry.key)),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        PrimaryPillButton(
          label: '提取为菜品草稿',
          icon: CupertinoIcons.doc_text_search,
          loading: _generating,
          onPressed: _generateFromRecipe,
        ),
      ],
    );
  }

  Widget _buildReviewBody(int selectedCount) {
    final batch = _activeBatch!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allSelected = _drafts.isNotEmpty && _drafts.every((d) => d.selected);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
            children: [
              // Safety & provider transparency notice
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: batch.degraded ? AppColors.amberSoft : AppColors.oliveSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: batch.degraded ? AppColors.amberBorder : AppColors.oliveBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          batch.degraded
                              ? CupertinoIcons.exclamationmark_circle
                              : CupertinoIcons.checkmark_shield,
                          size: 16,
                          color: batch.degraded ? AppColors.amber : AppColors.olive,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '草稿审核 · 共生成 ${_drafts.length} 道菜',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: batch.degraded ? AppColors.amber : AppColors.olive,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      batch.warning.isNotEmpty
                          ? '${batch.warning}\n确认后才会加入正式菜单；配方用料默认仅写入做法备注，不自动扣减库存。'
                          : '确认后才会加入正式菜单；配方用料默认仅写入做法备注，不会自动影响家里库存。',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textPrimary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 10),
                InfoBanner(message: _error!),
              ],

              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    '已选 $selectedCount / ${_drafts.length} 道',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    onPressed: () {
                      setState(() {
                        for (final d in _drafts) {
                          d.selected = !allSelected;
                        }
                      });
                    },
                    child: Text(
                      allSelected ? '取消全选' : '全选',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              ..._drafts.asMap().entries.map((entry) => _buildDraftCard(entry.key, entry.value)),
            ],
          ),
        ),

        // Sticky confirm bar
        Container(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(context).padding.bottom + 12,
          ),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.surface,
            border: Border(
              top: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.border),
            ),
          ),
          child: PrimaryPillButton(
            label: '确认加入菜单（$selectedCount 道菜）',
            icon: CupertinoIcons.checkmark_alt,
            loading: _confirming,
            onPressed: selectedCount > 0 ? _confirmBatch : null,
          ),
        ),
      ],
    );
  }

  Widget _buildDraftCard(int idx, _EditableDraft item) {
    final coverPath = item.source.coverImage;
    final coverUrl = coverPath != null ? _signedUrls[coverPath] : null;
    final catText = item.categoryCtrl.text.trim();
    final willCreateCat = catText.isNotEmpty && !_isExistingCategory(catText);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        border: item.selected ? Border.all(color: AppColors.primaryBorder) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () => setState(() => item.selected = !item.selected),
                  child: Icon(
                    item.selected
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    color: item.selected ? AppColors.accent : AppColors.textMuted,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 10),
                if (coverPath != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AppImage(
                      source: coverUrl,
                      width: 46,
                      height: 46,
                      fallback: Container(
                        width: 46,
                        height: 46,
                        color: AppColors.surfaceSoft,
                        child: const Icon(CupertinoIcons.photo, size: 20, color: AppColors.textMuted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: TextField(
                    controller: item.nameCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      hintText: '菜品名称',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: item.expanded ? '收起详情' : '展开编辑详情',
                  onPressed: () => setState(() => item.expanded = !item.expanded),
                  icon: Icon(
                    item.expanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SmallTag(
                  label: catText.isEmpty ? '未分类' : (willCreateCat ? '$catText · 自动新建' : catText),
                  bg: willCreateCat ? AppColors.oliveSoft : AppColors.primaryLight,
                  fg: willCreateCat ? AppColors.olive : AppColors.primary,
                ),
                GestureDetector(
                  onTap: () => setState(() => item.isSignature = !item.isSignature),
                  child: SmallTag(
                    label: item.isSignature ? '★ 主厨招牌' : '+ 设为招牌',
                    bg: item.isSignature ? AppColors.amberSoft : AppColors.surfaceSoft,
                    fg: item.isSignature ? AppColors.amber : AppColors.textSecondary,
                  ),
                ),
                if (item.source.needsReview)
                  const SmallTag(
                    label: '建议核对',
                    bg: AppColors.accentSoft,
                    fg: AppColors.accent,
                  ),
                ...item.parsedTags().take(4).map((t) => SmallTag(label: '#$t')),
              ],
            ),

            if (!item.expanded && item.descCtrl.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                item.descCtrl.text.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
              ),
            ],

            if (item.expanded) ...[
              const SizedBox(height: 12),
              TextField(
                controller: item.categoryCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '分类名称（已有分类自动匹配，不存在则新建）',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: item.descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '菜品简介',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: item.tagsCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '风味标签（用顿号或逗号隔开）',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: item.recipeCtrl,
                maxLines: 4,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: '做法步骤',
                  isDense: true,
                  alignLabelWithHint: true,
                ),
              ),
              if (item.suggestedIngredients.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'AI 参考用料',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: item.suggestedIngredients
                      .map((ing) => SmallTag(label: ing.displayText))
                      .toList(),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '同步关联到家里已有食材库',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '默认关闭，仅把参考用料写入做法备注，不影响库存扣减',
                            style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: item.linkIngredients,
                      activeTrackColor: AppColors.accent,
                      onChanged: (v) => setState(() => item.linkIngredients = v),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
