import 'quick_menu_screen.dart';
import '../utils/language.dart';
import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'theme_plus_screen.dart';
import 'dish_form_screen.dart';
import 'members_screen.dart';

class KitchenFormScreen extends StatefulWidget {
  final Kitchen? existing;
  final bool? showPlusOverride;

  const KitchenFormScreen({super.key, this.existing, this.showPlusOverride});

  @override
  State<KitchenFormScreen> createState() => _KitchenFormScreenState();
}

class _KitchenFormScreenState extends State<KitchenFormScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _nickCtrl;
  late final TextEditingController _chefBioCtrl;
  late final TextEditingController _storyCtrl;
  late final TextEditingController _bookingHoursCtrl;

  String? _coverPath;
  String? _coverPreviewUrl;
  bool _coverCleared = false;
  String _themeId = 'retro_bistro';
  String _openStatus = 'open';
  String _menuStyle = 'list';
  String _inventoryMode = 'light'; // New kitchens default to lightweight mode
  bool _isPublic = false;
  bool _saving = false;
  bool _expanded = false;
  bool _uploadingCover = false;
  String? _error;
  UserEntitlement _entitlement = const UserEntitlement();

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    _nickCtrl = TextEditingController(text: widget.existing?.myNickname ?? '');
    _chefBioCtrl = TextEditingController(text: widget.existing?.chefBio ?? '');
    _storyCtrl = TextEditingController(text: widget.existing?.story ?? '');
    _bookingHoursCtrl = TextEditingController(text: widget.existing?.bookingHours ?? '');
    _themeId = widget.existing?.themeId ?? 'retro_bistro';
    _openStatus = widget.existing?.openStatus ?? 'open';
    _menuStyle = widget.existing?.menuStyle ?? 'list';
    _inventoryMode = widget.existing?.inventoryMode ?? 'light';
    _isPublic = widget.existing?.isPublic ?? AppConfig.enablePublicKitchens;
    _coverPath = widget.existing?.coverPath;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadEntitlement();
      if (_coverPath != null && _coverPath!.isNotEmpty) {
        _loadExistingCover();
      }
    });
  }

  Future<void> _loadEntitlement() async {
    try {
      final bundle = await AppStateScope.read(context).backend.fetchEntitlement();
      if (mounted) {
        setState(() => _entitlement = bundle.entitlement);
      }
    } catch (_) {}
  }

  Future<void> _openThemePlus() async {
    await pushCupertino(
      context,
      ThemePlusScreen(initialKitchenId: widget.existing?.id),
    );
    if (!mounted) return;
    await _loadEntitlement();
    if (_isEdit && mounted) {
      try {
        final kitchens = await AppStateScope.read(context).backend.fetchMyKitchens();
        final refreshed = kitchens.where((k) => k.id == widget.existing!.id).firstOrNull;
        if (mounted && refreshed != null && refreshed.themeId != _themeId) {
          setState(() => _themeId = refreshed.themeId);
        }
      } catch (_) {}
    }
  }

  Future<void> _loadExistingCover() async {
    final path = _coverPath;
    if (path == null || path.isEmpty) return;
    try {
      final urls = await AppStateScope.read(context).backend.signImageUrls([path]);
      if (mounted && urls[path] != null) {
        setState(() => _coverPreviewUrl = urls[path]);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _nickCtrl.dispose();
    _chefBioCtrl.dispose();
    _storyCtrl.dispose();
    _bookingHoursCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_uploadingCover) return;
    final picked = await pickKitchenCoverSheet(
      context,
      hasExisting: _coverPath != null && _coverPath!.isNotEmpty,
    );
    if (picked == null || !mounted) return;

    if (picked.removed) {
      setState(() {
        _coverPath = null;
        _coverPreviewUrl = null;
        _coverCleared = true;
      });
      return;
    }

    if (picked.bytes == null) return;
    setState(() {
      _uploadingCover = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final path = await backend.uploadKitchenCover(
        picked.bytes!,
        picked.filename ?? 'kitchen-cover.jpg',
      );
      final signed = await backend.signImageUrls([path]);
      if (!mounted) return;
      setState(() {
        _coverPath = path;
        _coverPreviewUrl = signed[path];
        _coverCleared = false;
      });
      showAppToast(context, '封面图片已上传');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _uploadingCover) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = copyFor(context, 'Name your kitchen first', '请先给厨房起个名字'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      if (_isEdit) {
        final updated = await state.backend.updateKitchen(
          widget.existing!.id,
          name: name,
          description: _descCtrl.text.trim(),
          isPublic: _isPublic,
          linkIngredients: _inventoryMode != 'light',
          inventoryMode: _inventoryMode,
          coverPath: _coverCleared ? null : _coverPath,
          clearCover: _coverCleared,
          themeId: _themeId,
          story: _storyCtrl.text.trim(),
          chefBio: _chefBioCtrl.text.trim(),
          openStatus: _openStatus,
          bookingHours: _bookingHoursCtrl.text.trim(),
          menuStyle: _menuStyle,
        );
        if (!mounted) return;
        showAppToast(context, '小馆资料已更新');
        Navigator.of(context).pop(updated);
      } else {
        final created = await state.backend.createKitchen(
          name: name,
          description: _descCtrl.text.trim(),
          coverPath: _coverPath,
          themeId: _themeId,
          story: _storyCtrl.text.trim(),
          chefBio: _chefBioCtrl.text.trim(),
          openStatus: _openStatus,
          bookingHours: _bookingHoursCtrl.text.trim(),
          menuStyle: _menuStyle,
          inventoryMode: _inventoryMode,
          isPublic: _isPublic,
          linkIngredients: _inventoryMode != 'light',
          nickname: _nickCtrl.text.trim(),
        );
        await state.refreshBadges();
        if (!mounted) return;
        state.bumpDataVersion();
        setState(() => _saving = false);
        final next = await showCupertinoModalPopup<String>(
          context: context,
          builder: (ctx) => CupertinoActionSheet(
            title: Text(copyFor(context, '${created.name} is open', '「${created.name}」已开张')),
            message: Text(copyFor(context, 'Build a menu or invite friends to order.', '现在就可以加菜，或邀请亲友一起点餐。')),
            actions: [
              CupertinoActionSheetAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(ctx, 'quick'),
                child: Text(copyFor(ctx, 'Pick from common dishes (recommended)', '从常见菜库批量加菜（推荐）')),
              ),
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(ctx, 'dish'),
                child: Text(copyFor(context, 'Add a dish manually', '添加第一道菜')),
              ),
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(ctx, 'invite'),
                child: Text(copyFor(ctx, 'Invite friends', '邀请亲友')),
              ),
            ],
            cancelButton: CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx),
              child: Text(copyFor(context, 'Maybe later', '稍后再说')),
            ),
          ),
        );
        if (!mounted) return;
        if (next != null) {
          await pushCupertino(context, next == 'quick'
              ? QuickMenuScreen(kitchenId: created.id)
              : next == 'dish'
              ? DishFormScreen(kitchenId: created.id)
              : MembersScreen(kitchenId: created.id));
        }
        if (mounted) Navigator.of(context).pop(created);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除这个厨房？'),
        content: Text('删除「${widget.existing!.name}」后，菜单、食材和点单记录将一并移除且无法恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(copyFor(context, 'Cancel', '取消')),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final state = AppStateScope.read(context);
      await state.backend.deleteKitchen(widget.existing!.id);
      await state.refreshBadges();
      if (!mounted) return;
      showAppToast(context, '厨房已删除');
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasCover = _coverPreviewUrl != null && _coverPreviewUrl!.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? copyFor(context, 'Kitchen settings', '资料与可见性') : copyFor(context, 'New kitchen', '新建厨房'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          if (_error != null) InfoBanner(message: _error!),

          // Custom Kitchen Cover Photo Uploader
          GestureDetector(
            onTap: _pickCover,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                children: [
                  KitchenCoverBanner(
                    imageUrl: _coverPreviewUrl,
                    name: _nameCtrl.text.trim().isEmpty ? '厨' : _nameCtrl.text.trim(),
                    height: 176,
                  ),
                  Positioned.fill(
                    child: Container(
                      color: hasCover ? Colors.black.withValues(alpha: 0.16) : Colors.transparent,
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          color: Colors.black.withValues(alpha: 0.56),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_uploadingCover)
                                const CupertinoActivityIndicator(color: Colors.white, radius: 7)
                              else
                                const Icon(CupertinoIcons.photo, color: Colors.white, size: 14),
                              const SizedBox(width: 6),
                              Text(
                                hasCover ? copyFor(context, 'Change cover', '更换封面') : copyFor(context, 'Add cover', '添加封面'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _nameCtrl,
                  maxLength: 30,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: copyFor(context, 'Kitchen name', '厨房名称'),
                    hintText: copyFor(context, 'e.g. Sam’s Sunday Kitchen', '例如：老王家的小灶'),
                    counterText: '',
                  ),
                ),
                if (!_isEdit && !_expanded)
                  Text(copyFor(context, 'All you need is a name. Add dishes and track ingredients later.', '只需一个名字。默认按轻量模式开张，稍后可以添加菜品和设置库存。')),
                if (_isEdit || _expanded) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _descCtrl,
                  maxLines: 3,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: copyFor(context, 'About (optional)', '简介（选填）'),
                    hintText: copyFor(context, 'What’s on the menu?', '简单介绍一下厨房'),
                    counterText: '',
                  ),
                ),
                if (!_isEdit) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nickCtrl,
                    maxLength: 12,
                    decoration: InputDecoration(
                      labelText: copyFor(context, 'Host (optional)', '主厨称呼（选填）'),
                      hintText: copyFor(context, 'e.g. Chef Alex', '例如：大厨、妈妈'),
                      counterText: '',
                    ),
                  ),
                ],
                ],
              ],
            ),
          ),

          if (!_isEdit)
            TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: 14),
              label: Text(_expanded ? copyFor(context, 'Show less', '收起更多设置') : copyFor(context, 'Hours, theme & pantry', '更多设置 · 营业、风格与库存')),
            ),
          if (_isEdit || _expanded) ...[
          const SectionHeader(title: '小馆个性与营业状态（选填）'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('营业状态', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<String>(
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: _openStatus,
                    children: const {
                      'open': Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('今日营业', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      'reservation': Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('仅接受预约', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      'closed': Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('暂时打烊', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => _openStatus = v);
                    },
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _chefBioCtrl,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: '主厨介绍（选填）',
                    hintText: '例如：周末爱炖肉的私房主厨',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _storyCtrl,
                  maxLines: 3,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: '店铺故事（选填）',
                    hintText: '写一句属于你们餐桌的故事',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bookingHoursCtrl,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: '可预约时间（选填）',
                    hintText: '例如：周五晚 · 周末全天',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        (widget.showPlusOverride ?? AppConfig.enablePlusSubscription)
                            ? '小馆风格氛围（6 套主题）'
                            : '小馆风格氛围（3 套主题）',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: _openThemePlus,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            (widget.showPlusOverride ?? AppConfig.enablePlusSubscription)
                                ? (_entitlement.isPlus ? '预览全部主题' : '预览 / Plus')
                                : '预览主题',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(CupertinoIcons.chevron_right, size: 13, color: AppColors.accent),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Builder(
                  builder: (_) {
                    final showPlus = widget.showPlusOverride ?? AppConfig.enablePlusSubscription;
                    final presets = showPlus ? KitchenThemePreset.all : KitchenThemePreset.freePresets;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1.72,
                      ),
                      itemCount: presets.length,
                      itemBuilder: (_, idx) {
                        final preset = presets[idx];
                        final active = _themeId == preset.id;
                        final unlocked = _entitlement.isThemeUnlocked(preset.id);
                        return GestureDetector(
                          onTap: () {
                            if (unlocked) {
                              setState(() => _themeId = preset.id);
                            } else {
                              showAppToast(context, '「${preset.name}」为 Tablejo Plus 主题，可前往预览或解锁');
                              _openThemePlus();
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            decoration: BoxDecoration(
                              color: preset.paper,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: active ? preset.accent : AppColors.border,
                                width: active ? 2.0 : 0.9,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 15,
                                      height: 15,
                                      decoration: BoxDecoration(
                                        color: preset.headerBg,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: preset.accent, width: 1.8),
                                      ),
                                    ),
                                    const Spacer(),
                                    if (active)
                                      SmallTag(label: '已选', bg: preset.badgeBg, fg: preset.accent)
                                    else if (preset.isPlus && !unlocked)
                                      const SmallTag(
                                        label: 'Plus',
                                        icon: CupertinoIcons.lock_fill,
                                        bg: AppColors.amberSoft,
                                        fg: AppColors.amber,
                                      )
                                    else
                                      SmallTag(
                                        label: preset.isPlus ? 'Plus' : '免费',
                                        bg: preset.badgeBg,
                                        fg: preset.accent,
                                      ),
                                  ],
                                ),
                                const Spacer(),
                                Text(
                                  preset.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                                    color: preset.ink,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  preset.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: preset.ink.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 14),
                const Text('默认菜单展示样式', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<String>(
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: _menuStyle,
                    children: const {
                      'list': Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('精致菜单列表', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      'card': Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('大图画册卡片', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => _menuStyle = v);
                    },
                  ),
                ),
              ],
            ),
          ),

          const SectionHeader(title: '设置'),
          AppCard(
            child: Column(
              children: [
                if (AppConfig.enablePublicKitchens) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('公开厨房', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                            const SizedBox(height: 3),
                            Text(
                              _isPublic ? '所有人都能在首页看到并点菜' : '私密厨房：仅厨房成员可见，凭邀请码加入',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      CupertinoSwitch(
                        value: _isPublic,
                        activeTrackColor: context.skin.switchActiveColor,
                        inactiveTrackColor: context.skin.switchInactiveColor,
                        onChanged: (v) => setState(() => _isPublic = v),
                      ),
                    ],
                  ),
                ] else
                  const Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('共享范围', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                            SizedBox(height: 3),
                            Text(
                              '仅亲友凭邀请码加入 · 公开厨房暂未开放',
                              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                const Divider(height: 24),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('库存与备菜模式', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 3),
                    Text(
                      _inventoryMode == 'light'
                          ? '轻量模式（新厨房推荐）：不强制维护克数，手动标可做/需买菜'
                          : _inventoryMode == 'smart'
                              ? '智能模式：食材仅标有/快用完/没有，自动推荐今日可做菜'
                              : '精确模式：精确追踪余量、未来预约预留与出餐自动核销',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<String>(
                        backgroundColor: context.skin.segmentedTrackColor,
                        thumbColor: context.skin.segmentedThumbColor,
                        groupValue: _inventoryMode,
                        children: const {
                          'light': Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('轻量', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                          'smart': Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('智能', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                          'exact': Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('精确', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) setState(() => _inventoryMode = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ],
          const SizedBox(height: 22),
          PrimaryPillButton(
            label: _isEdit ? copyFor(context, 'Save changes', '保存修改') : copyFor(context, 'Create kitchen', '创建厨房'),
            loading: _saving || _uploadingCover,
            onPressed: _save,
          ),
          if (_isEdit && widget.existing!.isOwner) ...[
            const SizedBox(height: 12),
            GhostPillButton(
              label: '删除厨房',
              danger: true,
              onPressed: _saving ? null : _delete,
            ),
          ],
        ],
      ),
    );
  }
}
