import 'dart:ui' as ui;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import '../widgets/sticker_art.dart';
import 'weekly_table_report_screen.dart';

const List<String> kMemoryMoods = ['暖胃', '欢聚', '家常', '微醺', '庆祝', '治愈'];

String memoryVisibilityDesc(String vis) {
  switch (vis) {
    case 'participants':
      return '同桌可见（参与者可共同传图留言）';
    case 'friends':
      return '好友可见（已互加好友可见与互动）';
    default:
      return '仅自己可见（默认私密）';
  }
}

/// Reusable one-tap capture dialog for OrderDetailScreen & MealEventDetailScreen.
Future<void> showCaptureMemorySheet(
  BuildContext context, {
  int? orderId,
  int? mealEventId,
  required String defaultTitle,
  String defaultMood = '暖胃',
  String defaultStory = '',
}) async {
  assert(orderId != null || mealEventId != null);
  final backend = AppStateScope.read(context).backend;
  final titleCtrl = TextEditingController(text: defaultTitle);
  final storyCtrl = TextEditingController(text: defaultStory);
  String mood = defaultMood;
  String visibility = 'private'; // Strict default-private

  final captured = await showModalBottomSheet<MemoryCaptureResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) {
      bool saving = false;
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('沉淀为美食回忆', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text(
                    '默认仅自己可见；选择「同桌可见」后，一起吃饭的朋友可共同补充照片和留言。',
                    style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: '回忆标题', isDense: true),
                  ),
                  const SizedBox(height: 10),
                  const Text('当时氛围', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kMemoryMoods.map((m) {
                      final on = mood == m;
                      return GestureDetector(
                        onTap: () => setSheetState(() => mood = m),
                        child: SmallTag(
                          label: m,
                          bg: on ? AppColors.accentSoft : AppColors.surfaceSoft,
                          fg: on ? AppColors.accent : AppColors.textSecondary,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('可见范围（隐私控制）', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final opt in const [
                        ('private', '🔒 仅自己可见'),
                        ('participants', '👥 同桌可见'),
                        ('friends', '🌿 好友可见'),
                      ])
                        GestureDetector(
                          onTap: () => setSheetState(() => visibility = opt.$1),
                          child: SmallTag(
                            label: opt.$2,
                            bg: visibility == opt.$1 ? AppColors.primary : AppColors.surfaceSoft,
                            fg: visibility == opt.$1 ? Colors.white : AppColors.textPrimary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: storyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: '记录一句感受或小故事（选填）', isDense: true),
                  ),
                  const SizedBox(height: 16),
                  PrimaryPillButton(
                    label: '存入美食回忆录',
                    icon: CupertinoIcons.book_fill,
                    loading: saving,
                    onPressed: () async {
                      setSheetState(() => saving = true);
                      try {
                        final res = orderId != null
                            ? await backend.captureMemoryFromOrder(
                                orderId,
                                title: titleCtrl.text.trim(),
                                story: storyCtrl.text.trim(),
                                mood: mood,
                                visibility: visibility,
                              )
                            : await backend.captureMemoryFromMealEvent(
                                mealEventId!,
                                title: titleCtrl.text.trim(),
                                story: storyCtrl.text.trim(),
                                mood: mood,
                                visibility: visibility,
                              );
                        if (ctx.mounted) Navigator.pop(ctx, res);
                      } catch (e) {
                        setSheetState(() => saving = false);
                        if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  if (captured != null && context.mounted) {
    AppStateScope.read(context).bumpDataVersion();
    showAppToast(
      context,
      captured.alreadyExists ? '这顿饭已经沉淀过回忆了，为你直接打开' : '已存入美食回忆录！',
    );
    await pushCupertino(context, FoodMemoryDetailScreen(memoryId: captured.memory.id));
  }
}

class FoodMemoriesScreen extends StatefulWidget {
  final int initialSegment; // 0 = timeline, 1 = calendar, 2 = photo wall
  final int? initialKitchenId;

  const FoodMemoriesScreen({super.key, this.initialSegment = 0, this.initialKitchenId});

  @override
  State<FoodMemoriesScreen> createState() => _FoodMemoriesScreenState();
}

class _FoodMemoriesScreenState extends State<FoodMemoriesScreen> {
  late int _segment;
  int? _filterKitchenId;
  String? _filterParticipantId;
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _weekStart = startOfWeekMonday(DateTime.now());
  String? _timelineSelectedDate;
  String? _selectedDay;

  List<MealMemory> _memories = [];
  List<Kitchen> _kitchens = [];
  FriendsBundle _friends = const FriendsBundle();
  Map<String, String> _signedUrls = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment;
    _filterKitchenId = widget.initialKitchenId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final memories = await backend.fetchMemories(
        kitchenId: _filterKitchenId,
        participantId: _filterParticipantId,
      );
      final kitchens = await backend.fetchMyKitchens();
      FriendsBundle friends = const FriendsBundle();
      try {
        friends = await backend.fetchFriends();
      } catch (_) {}

      final paths = <String>[
        for (final m in memories)
          for (final p in m.photos) p.imagePath,
      ];
      final signed = paths.isNotEmpty ? await backend.signImageUrls(paths) : <String, String>{};

      if (!mounted) return;
      setState(() {
        _memories = memories;
        _kitchens = kitchens;
        _friends = friends;
        _signedUrls = signed;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateMemorySheet() async {
    final backend = AppStateScope.read(context).backend;
    final titleCtrl = TextEditingController();
    final storyCtrl = TextEditingController();
    final dishNamesCtrl = TextEditingController();
    final picker = ImagePicker();
    int inputMode = 0; // 0 = 文字记录, 1 = 拍照补记
    DateTime selectedDate = DateTime.now();
    Uint8List? pickedPhotoBytes;
    String? pickedPhotoName;
    String mood = '暖胃';
    String visibility = 'private'; // Strict default-private
    int? selectedKitchenId = _filterKitchenId ?? _kitchens.firstOrNull?.id;
    final chosenFriends = <String>{};

    final created = await showModalBottomSheet<MealMemory>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        bool saving = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final skin = ctx.skin;
            Future<void> pickPhoto(ImageSource src) async {
              try {
                final file = await picker.pickImage(
                  source: src,
                  maxWidth: 1440,
                  imageQuality: 84,
                );
                if (file == null) return;
                final bytes = await file.readAsBytes();
                setSheetState(() {
                  pickedPhotoBytes = bytes;
                  pickedPhotoName = file.name;
                });
              } catch (e) {
                if (ctx.mounted) {
                  showAppToast(ctx, friendlyError(e), isError: true);
                }
              }
            }

            final dateIso = formatDateIso(selectedDate);
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: skin.cardBorderColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('记一顿美食回忆', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        ),
                        GestureDetector(
                          key: const ValueKey('memory.date_picker'),
                          onTap: () async {
                            final picked = await showNoshDatePickerSheet(
                              ctx,
                              initialDate: selectedDate,
                            );
                            if (picked != null) {
                              setSheetState(() => selectedDate = picked);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: skin.surfaceSoftColor,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: skin.cardBorderColor, width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.calendar, size: 13, color: skin.inkColor),
                                const SizedBox(width: 5),
                                Text(
                                  dateIso,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: skin.inkColor,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(CupertinoIcons.pencil, size: 11, color: skin.mutedInkColor),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<int>(
                        backgroundColor: skin.segmentedTrackColor,
                        thumbColor: skin.segmentedThumbColor,
                        groupValue: inputMode,
                        children: const {
                          0: Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('文字记录', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                          1: Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('拍照补记', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) setSheetState(() => inputMode = v);
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (inputMode == 1) ...[
                      DashedViewfinderFrame(
                        padding: const EdgeInsets.all(14),
                        child: pickedPhotoBytes != null
                            ? Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Image.memory(
                                      pickedPhotoBytes!,
                                      width: double.infinity,
                                      height: 150,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  Positioned(
                                    right: 8,
                                    top: 8,
                                    child: GestureDetector(
                                      onTap: () => setSheetState(() {
                                        pickedPhotoBytes = null;
                                        pickedPhotoName = null;
                                      }),
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: const BoxDecoration(
                                          color: Color(0x99000000),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(CupertinoIcons.xmark, size: 14, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  Icon(CupertinoIcons.camera_viewfinder, size: 34, color: skin.secondaryInkColor),
                                  const SizedBox(height: 8),
                                  Text(
                                    '拍一张或从相册挑一张当晚的美食照',
                                    style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: GhostPillButton(
                                          label: '拍一张',
                                          icon: CupertinoIcons.camera,
                                          onPressed: () => pickPhoto(ImageSource.camera),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: GhostPillButton(
                                          label: '从相册选',
                                          icon: CupertinoIcons.photo,
                                          onPressed: () => pickPhoto(ImageSource.gallery),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: '标题（如：雨夜的一锅红烧肉）',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: dishNamesCtrl,
                      decoration: const InputDecoration(
                        labelText: '吃了哪些菜（用顿号或逗号分隔）',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_kitchens.isNotEmpty) ...[
                      const Text('关联厨房（选填）', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          GestureDetector(
                            onTap: () => setSheetState(() => selectedKitchenId = null),
                            child: SmallTag(
                              label: '不限厨房',
                              bg: selectedKitchenId == null ? AppColors.primary : AppColors.surfaceSoft,
                              fg: selectedKitchenId == null ? Colors.white : AppColors.textSecondary,
                            ),
                          ),
                          ..._kitchens.take(6).map((k) {
                            final on = selectedKitchenId == k.id;
                            return GestureDetector(
                              onTap: () => setSheetState(() => selectedKitchenId = k.id),
                              child: SmallTag(
                                label: k.name,
                                bg: on ? AppColors.primary : AppColors.surfaceSoft,
                                fg: on ? Colors.white : AppColors.textSecondary,
                              ),
                            );
                          }),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    const Text('氛围标签', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: kMemoryMoods.map((m) {
                        final on = mood == m;
                        return GestureDetector(
                          onTap: () => setSheetState(() => mood = m),
                          child: SmallTag(
                            label: m,
                            bg: on ? AppColors.accentSoft : AppColors.surfaceSoft,
                            fg: on ? AppColors.accent : AppColors.textSecondary,
                          ),
                        );
                      }).toList(),
                    ),
                    if (_friends.friends.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text('同桌好友（选填）', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _friends.friends.map((f) {
                          final on = chosenFriends.contains(f.friendUserId);
                          return GestureDetector(
                            onTap: () => setSheetState(() {
                              if (on) {
                                chosenFriends.remove(f.friendUserId);
                              } else {
                                chosenFriends.add(f.friendUserId);
                              }
                            }),
                            child: SmallTag(
                              label: on ? '✓ ${f.displayName}' : f.displayName,
                              bg: on ? AppColors.oliveSoft : AppColors.surfaceSoft,
                              fg: on ? AppColors.olive : AppColors.textSecondary,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    const Text('隐私可见性', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final opt in const [
                          ('private', '🔒 仅自己可见'),
                          ('participants', '👥 同桌可见'),
                          ('friends', '🌿 好友可见'),
                        ])
                          GestureDetector(
                            onTap: () => setSheetState(() => visibility = opt.$1),
                            child: SmallTag(
                              label: opt.$2,
                              bg: visibility == opt.$1 ? AppColors.primary : AppColors.surfaceSoft,
                              fg: visibility == opt.$1 ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: storyCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: '餐桌故事与心情', isDense: true),
                    ),
                    const SizedBox(height: 16),
                    PrimaryPillButton(
                      label: '保存回忆',
                      icon: CupertinoIcons.check_mark,
                      loading: saving,
                      onPressed: () async {
                        if (titleCtrl.text.trim().isEmpty) {
                          showAppToast(ctx, '请先填写回忆标题', isError: true);
                          return;
                        }
                        setSheetState(() => saving = true);
                        try {
                          final rawDishes = dishNamesCtrl.text
                              .split(RegExp(r'[、,，\n]+'))
                              .map((s) => s.trim())
                              .where((s) => s.isNotEmpty)
                              .map((name) => MemoryDishItem(dishName: name))
                              .toList();
                          final parts = _friends.friends
                              .where((f) => chosenFriends.contains(f.friendUserId))
                              .map((f) => MemoryParticipant(userId: f.friendUserId, displayName: f.displayName))
                              .toList();
                          final mem = await backend.createMemory(
                            title: titleCtrl.text.trim(),
                            story: storyCtrl.text.trim(),
                            mood: mood,
                            memoryDate: dateIso,
                            kitchenId: selectedKitchenId,
                            visibility: visibility,
                            dishes: rawDishes,
                            participants: parts,
                          );
                          if (pickedPhotoBytes != null) {
                            try {
                              final path = await backend.uploadMemoryImage(
                                pickedPhotoBytes!,
                                pickedPhotoName ?? 'memory.jpg',
                              );
                              await backend.addMemoryPhoto(mem.id, imagePath: path);
                            } catch (_) {}
                          }
                          if (ctx.mounted) Navigator.pop(ctx, mem);
                        } catch (e) {
                          setSheetState(() => saving = false);
                          if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (created != null && mounted) {
      showAppToast(context, '已记录这段餐桌回忆');
      await pushCupertino(context, FoodMemoryDetailScreen(memoryId: created.id));
      _load();
    }
  }

  Future<void> _openSummaryCardSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const MemoryShareCardSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      appBar: AppBar(
        title: const Text('美食回忆录'),
        actions: [
          CupertinoButton(
            key: const ValueKey('memories.weekly_report'),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onPressed: () => pushCupertino(context, const WeeklyTableReportScreen()),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.doc_richtext, size: 15, color: skin.inkColor),
                const SizedBox(width: 3),
                Text(
                  '周报',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: skin.inkColor),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.only(right: 12, left: 4),
            onPressed: _openCreateMemorySheet,
            child: const Text(
              '记一顿',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.accent),
            ),
          ),
        ],
      ),
      body: SkinPaperBackground(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  backgroundColor: skin.segmentedTrackColor,
                  thumbColor: skin.segmentedThumbColor,
                  groupValue: _segment,
                  children: const {
                    0: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('时间轴', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                    1: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('用餐日历', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                    2: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('照片墙', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                  },
                  onValueChanged: (v) {
                    if (v != null) setState(() => _segment = v);
                  },
                ),
              ),
            ),
            // Filter bar (by kitchen & friend)
            if (_kitchens.isNotEmpty || _friends.friends.isNotEmpty)
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _filterChip(
                      label: '全部记录',
                      active: _filterKitchenId == null && _filterParticipantId == null,
                      onTap: () {
                        setState(() {
                          _filterKitchenId = null;
                          _filterParticipantId = null;
                        });
                        _load();
                      },
                    ),
                    ..._kitchens.take(4).map(
                          (k) => _filterChip(
                            label: k.name,
                            active: _filterKitchenId == k.id,
                            onTap: () {
                              setState(() {
                                _filterKitchenId = _filterKitchenId == k.id ? null : k.id;
                              });
                              _load();
                            },
                          ),
                        ),
                    ..._friends.friends.take(4).map(
                          (f) => _filterChip(
                            label: '同桌 · ${f.displayName}',
                            active: _filterParticipantId == f.friendUserId,
                            onTap: () {
                              setState(() {
                                _filterParticipantId =
                                    _filterParticipantId == f.friendUserId ? null : f.friendUserId;
                              });
                              _load();
                            },
                          ),
                        ),
                  ],
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CupertinoActivityIndicator())
                  : RefreshIndicator(
                      color: AppColors.primary,
                      onRefresh: _load,
                      child: _segment == 0
                          ? _buildTimelineView()
                          : (_segment == 1 ? _buildCalendarView() : _buildPhotoWallView()),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({required String label, required bool active, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: active ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineView() {
    final skin = context.skin;
    final markedDates = _memories
        .map((m) => m.memoryDate.length >= 10 ? m.memoryDate.substring(0, 10) : m.memoryDate)
        .toSet();
    final filtered = _timelineSelectedDate == null
        ? _memories
        : _memories.where((m) => m.memoryDate.startsWith(_timelineSelectedDate!)).toList();
    final monthPrefix = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}';
    final thisMonthCount = _memories.where((m) => m.memoryDate.startsWith(monthPrefix)).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
      children: [
        WeekDateStrip(
          weekStart: _weekStart,
          selectedDate: _timelineSelectedDate,
          markedDates: markedDates,
          onSelectDate: (iso) => setState(() => _timelineSelectedDate = iso),
          onChangeWeek: (nextMonday) => setState(() => _weekStart = nextMonday),
        ),
        const SizedBox(height: 12),
        LinedPaperCard(
          padding: const EdgeInsets.fromLTRB(24, 14, 14, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _timelineSelectedDate != null
                          ? '$_timelineSelectedDate · ${filtered.length} 顿回忆'
                          : '本月已记 $thisMonthCount 顿回忆',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: skin.inkColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _timelineSelectedDate != null
                          ? '点击上方日期再次取消筛选'
                          : '共 ${_memories.length} 篇美食回忆，默认仅自己可见',
                      style: TextStyle(
                        fontSize: 12,
                        color: skin.secondaryInkColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (_timelineSelectedDate != null)
                TextButton(
                  onPressed: () => setState(() => _timelineSelectedDate = null),
                  child: const Text('查看全部', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              CircleIconButton(
                icon: CupertinoIcons.photo_on_rectangle,
                semanticLabel: '回忆卡',
                onTap: _openSummaryCardSheet,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_error != null) ...[
          InfoBanner(message: _error!),
          const SizedBox(height: 10),
        ],
        if (filtered.isEmpty)
          LinedPaperCard(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 24),
            child: Column(
              children: [
                const Opacity(
                  opacity: 0.45,
                  child: HandDrawnSticker(
                    glyph: StickerGlyph.riceBowl,
                    size: 62,
                    angle: -0.05,
                    showDieCutBadge: false,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _timelineSelectedDate != null ? '这一天还没有记录' : '记下这一餐的味道',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: skin.inkColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '把一顿难忘的家常菜、好友围炉或刚完成的订单存进回忆录。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: skin.secondaryInkColor, height: 1.5),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: 190,
                  child: PrimaryPillButton(
                    label: '记下第一顿回忆',
                    icon: CupertinoIcons.plus,
                    onPressed: _openCreateMemorySheet,
                  ),
                ),
              ],
            ),
          )
        else
          for (final m in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _memoryCard(m),
            ),
      ],
    );
  }

  Widget _memoryCard(MealMemory m) {
    final visColor = m.visibility == 'private'
        ? AppColors.textMuted
        : (m.visibility == 'participants' ? AppColors.olive : AppColors.accent);
    final visBg = m.visibility == 'private'
        ? AppColors.surfaceSoft
        : (m.visibility == 'participants' ? AppColors.oliveSoft : AppColors.accentSoft);

    return AppCard(
      onTap: () async {
        await pushCupertino(context, FoodMemoryDetailScreen(memoryId: m.id));
        _load();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SmallTag(label: m.memoryDate, bg: AppColors.amberSoft, fg: AppColors.amber),
              if (m.mood.isNotEmpty) ...[
                const SizedBox(width: 6),
                SmallTag(label: m.mood, bg: AppColors.accentSoft, fg: AppColors.accent),
              ],
              const Spacer(),
              SmallTag(label: m.visibilityLabel, bg: visBg, fg: visColor),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            m.title,
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, letterSpacing: -0.2),
          ),
          if (m.kitchenName.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              m.kitchenName,
              style: const TextStyle(fontSize: 12.5, color: AppColors.accent, fontWeight: FontWeight.w600),
            ),
          ],
          if (m.story.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              m.story,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.45),
            ),
          ],
          if (m.dishes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: m.dishes
                  .take(5)
                  .map(
                    (d) => SmallTag(
                      label: d.dishName,
                      bg: AppColors.surfaceSoft,
                      fg: AppColors.textPrimary,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (m.photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: m.photos.take(5).length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final p = m.photos[i];
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AppImage(
                      source: _signedUrls[p.imagePath],
                      width: 68,
                      height: 68,
                      fit: BoxFit.cover,
                      fallback: Container(
                        width: 68,
                        height: 68,
                        color: AppColors.surfaceSoft,
                        alignment: Alignment.center,
                        child: const Icon(CupertinoIcons.photo, size: 18, color: AppColors.textMuted),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(CupertinoIcons.person_2, size: 13, color: AppColors.textMuted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  m.participants.map((p) => p.displayName).join('、'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ),
              if (m.notes.isNotEmpty) ...[
                const Icon(CupertinoIcons.chat_bubble_text, size: 13, color: AppColors.textMuted),
                const SizedBox(width: 4),
                Text(
                  '${m.notes.length} 条留言',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarView() {
    final year = _calendarMonth.year;
    final month = _calendarMonth.month;
    final monthPrefix = '$year-${month.toString().padLeft(2, '0')}';
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekday = DateTime(year, month, 1).weekday; // 1 = Mon .. 7 = Sun

    final byDate = <String, List<MealMemory>>{};
    for (final m in _memories) {
      if (m.memoryDate.startsWith(monthPrefix)) {
        byDate.putIfAbsent(m.memoryDate, () => []).add(m);
      }
    }

    final selectedList = _selectedDay != null
        ? (byDate[_selectedDay!] ?? const <MealMemory>[])
        : _memories.where((m) => m.memoryDate.startsWith(monthPrefix)).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
      children: [
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() {
                      _calendarMonth = DateTime(year, month - 1, 1);
                      _selectedDay = null;
                    }),
                    child: const Icon(CupertinoIcons.chevron_left, size: 18),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '$year年$month月 · ${byDate.length} 天有记录',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() {
                      _calendarMonth = DateTime(year, month + 1, 1);
                      _selectedDay = null;
                    }),
                    child: const Icon(CupertinoIcons.chevron_right, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
                    Expanded(
                      child: Center(
                        child: Text(w, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 4,
                  childAspectRatio: 1.0,
                ),
                itemCount: (firstWeekday - 1) + daysInMonth,
                itemBuilder: (_, idx) {
                  if (idx < firstWeekday - 1) return const SizedBox.shrink();
                  final day = idx - (firstWeekday - 1) + 1;
                  final dateStr = '$monthPrefix-${day.toString().padLeft(2, '0')}';
                  final hasMeals = byDate.containsKey(dateStr);
                  final isSelected = _selectedDay == dateStr;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _selectedDay = isSelected ? null : dateStr;
                    }),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primary
                            : (hasMeals ? AppColors.amberSoft : Colors.transparent),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$day',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: hasMeals || isSelected ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : (hasMeals ? AppColors.primary : AppColors.textSecondary),
                            ),
                          ),
                          if (hasMeals)
                            Container(
                              margin: const EdgeInsets.only(top: 2),
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: isSelected ? Colors.white : AppColors.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SectionHeader(
          title: _selectedDay != null ? '$_selectedDay 的餐桌记录' : '$year年$month月 全部记录',
        ),
        if (selectedList.isEmpty)
          const AppCard(
            child: Text(
              '这一天还没有美食记录，点右上角「记一顿」留住今天的味道吧。',
              style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
            ),
          )
        else
          ...selectedList.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _memoryCard(m),
            ),
          ),
      ],
    );
  }

  Widget _buildPhotoWallView() {
    final allPhotos = <({MealMemory memory, MemoryPhoto photo})>[
      for (final m in _memories)
        for (final p in m.photos) (memory: m, photo: p),
    ];
    if (allPhotos.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 60),
        children: const [
          EmptyStateView(
            icon: CupertinoIcons.photo_on_rectangle,
            title: '照片墙还是空的',
            subtitle: '打开任意一条美食回忆，你和同桌好友都可以上传当晚的餐桌合影或菜品特写。',
          ),
        ],
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.0,
      ),
      itemCount: allPhotos.length,
      itemBuilder: (_, idx) {
        final item = allPhotos[idx];
        return GestureDetector(
          onTap: () async {
            await pushCupertino(context, FoodMemoryDetailScreen(memoryId: item.memory.id));
            _load();
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AppImage(
                  source: _signedUrls[item.photo.imagePath],
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                  fallback: Container(
                    color: AppColors.surfaceSoft,
                    alignment: Alignment.center,
                    child: const Icon(CupertinoIcons.photo, size: 22, color: AppColors.textMuted),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xAA1F1812)],
                      ),
                    ),
                    child: Text(
                      item.photo.caption.isNotEmpty ? item.photo.caption : item.memory.memoryDate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class FoodMemoryDetailScreen extends StatefulWidget {
  final int memoryId;

  const FoodMemoryDetailScreen({super.key, required this.memoryId});

  @override
  State<FoodMemoryDetailScreen> createState() => _FoodMemoryDetailScreenState();
}

class _FoodMemoryDetailScreenState extends State<FoodMemoryDetailScreen> {
  MealMemory? _memory;
  Map<String, String> _signedUrls = {};
  final TextEditingController _noteCtrl = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final mem = await backend.fetchMemoryDetail(widget.memoryId);
      final paths = mem.photos.map((p) => p.imagePath).toList();
      final signed = paths.isNotEmpty ? await backend.signImageUrls(paths) : <String, String>{};
      if (!mounted) return;
      setState(() {
        _memory = mem;
        _signedUrls = signed;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeVisibility() async {
    final mem = _memory;
    if (mem == null || !mem.isAuthor) return;
    final next = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('调整这条回忆的可见范围'),
        message: Text('当前：${memoryVisibilityDesc(mem.visibility)}'),
        actions: [
          for (final opt in const [
            ('private', '🔒 仅自己可见（私密）'),
            ('participants', '👥 同桌可见（参与者可传图留言）'),
            ('friends', '🌿 好友可见（已互加好友可互动）'),
          ])
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, opt.$1),
              child: Text(opt.$2),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (next == null || next == mem.visibility || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await AppStateScope.read(context).backend.updateMemory(mem.id, visibility: next);
      if (mounted) {
        setState(() => _memory = updated);
        showAppToast(context, '已切换为「${updated.visibilityLabel}」');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadCollaborativePhoto() async {
    final mem = _memory;
    if (mem == null || !mem.canContribute || _busy) return;
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 84);
    if (picked == null || !mounted) return;

    final captionCtrl = TextEditingController();
    final caption = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('补充一张照片'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(controller: captionCtrl, placeholder: '照片小备注（选填）'),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, captionCtrl.text.trim()),
            child: const Text('上传'),
          ),
        ],
      ),
    );
    if (caption == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final backend = AppStateScope.read(context).backend;
      final bytes = await picked.readAsBytes();
      final path = await backend.uploadMemoryImage(bytes, picked.name);
      await backend.addMemoryPhoto(mem.id, imagePath: path, caption: caption);
      if (mounted) {
        showAppToast(context, '已添加到本场相册');
        await _load();
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitNote() async {
    final mem = _memory;
    final text = _noteCtrl.text.trim();
    if (mem == null || text.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await AppStateScope.read(context).backend.addMemoryNote(mem.id, text);
      _noteCtrl.clear();
      await _load();
      if (mounted) showAppToast(context, '留言已发布');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteMemory() async {
    final mem = _memory;
    if (mem == null || !mem.isAuthor) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除这条回忆？'),
        content: const Text('删除后照片与留言记录将一并移除，不可恢复。'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AppStateScope.read(context).backend.deleteMemory(mem.id);
      if (mounted) {
        showAppToast(context, '已删除');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mem = _memory;
    final myUid = AppStateScope.read(context).backend.currentUser?.id ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(mem?.title ?? '美食回忆详情'),
        actions: [
          if (mem != null && mem.isAuthor)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 12),
              onPressed: _deleteMemory,
              child: const Icon(CupertinoIcons.trash, size: 19, color: AppColors.danger),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : (mem == null
              ? Center(child: InfoBanner(message: _error ?? '找不到这条回忆'))
              : RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
                    children: [
                      // Hero card
                      AppCard(
                        color: AppColors.surfaceSoft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                SmallTag(label: mem.memoryDate, bg: AppColors.amberSoft, fg: AppColors.amber),
                                if (mem.mood.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  SmallTag(label: mem.mood, bg: AppColors.accentSoft, fg: AppColors.accent),
                                ],
                                const Spacer(),
                                GestureDetector(
                                  onTap: mem.isAuthor ? _changeVisibility : null,
                                  child: SmallTag(
                                    label: mem.isAuthor ? '${mem.visibilityLabel} ▾' : mem.visibilityLabel,
                                    bg: AppColors.surface,
                                    fg: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              mem.title,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                            ),
                            if (mem.kitchenName.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '地点：${mem.kitchenName}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (mem.story.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                mem.story,
                                style: const TextStyle(fontSize: 14, height: 1.55, color: AppColors.textPrimary),
                              ),
                            ],
                            if (mem.participants.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: mem.participants
                                    .map(
                                      (p) => SmallTag(
                                        label: p.role == 'host' ? '👨‍🍳 ${p.displayName}' : p.displayName,
                                        bg: AppColors.surface,
                                        fg: AppColors.textSecondary,
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (mem.dishes.isNotEmpty) ...[
                        const SectionHeader(title: '当晚菜单'),
                        AppCard(
                          child: Column(
                            children: [
                              for (var i = 0; i < mem.dishes.length; i++) ...[
                                if (i > 0) const Divider(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            mem.dishes[i].dishName,
                                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                                          ),
                                          if (mem.dishes[i].note.isNotEmpty)
                                            Text(
                                              mem.dishes[i].note,
                                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],

                      SectionHeader(
                        title: '餐桌相册 (${mem.photos.length})',
                        trailing: mem.canContribute
                            ? GestureDetector(
                                onTap: _uploadCollaborativePhoto,
                                child: const Text(
                                  '+ 传图',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.accent),
                                ),
                              )
                            : null,
                      ),
                      if (mem.photos.isEmpty)
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '还没有上传照片，和同桌好友一起留下这一餐的烟火气吧。',
                                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                              ),
                              if (mem.canContribute) ...[
                                const SizedBox(height: 10),
                                GhostPillButton(
                                  label: '上传第一张照片',
                                  icon: CupertinoIcons.photo_on_rectangle,
                                  onPressed: _uploadCollaborativePhoto,
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                          ),
                          itemCount: mem.photos.length,
                          itemBuilder: (_, idx) {
                            final ph = mem.photos[idx];
                            final canDel = mem.isAuthor || ph.uploaderId == myUid;
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: AppImage(
                                    source: _signedUrls[ph.imagePath],
                                    width: 110,
                                    height: 110,
                                    fit: BoxFit.cover,
                                    fallback: Container(
                                      color: AppColors.surfaceSoft,
                                      alignment: Alignment.center,
                                      child: const Icon(CupertinoIcons.photo, size: 20, color: AppColors.textMuted),
                                    ),
                                  ),
                                ),
                                if (canDel)
                                  Positioned(
                                    right: 4,
                                    top: 4,
                                    child: GestureDetector(
                                      onTap: () async {
                                        await AppStateScope.read(context)
                                            .backend
                                            .deleteMemoryPhoto(mem.id, ph.id);
                                        _load();
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: const BoxDecoration(
                                          color: Color(0x99000000),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(CupertinoIcons.xmark, size: 11, color: Colors.white),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),

                      SectionHeader(title: '同桌留言 (${mem.notes.length})'),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (mem.notes.isEmpty)
                              const Text(
                                '还没有留言，写下这一顿最难忘的味道或趣事吧。',
                                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                              )
                            else
                              for (var i = 0; i < mem.notes.length; i++) ...[
                                if (i > 0) const Divider(height: 16),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            mem.notes[i].authorName,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.accent,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            mem.notes[i].content,
                                            style: const TextStyle(fontSize: 13.5, height: 1.45),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (mem.isAuthor || mem.notes[i].authorId == myUid)
                                      GestureDetector(
                                        onTap: () async {
                                          await AppStateScope.read(context)
                                              .backend
                                              .deleteMemoryNote(mem.id, mem.notes[i].id);
                                          _load();
                                        },
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(CupertinoIcons.trash, size: 14, color: AppColors.textMuted),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            if (mem.canContribute) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: CupertinoTextField(
                                      controller: _noteCtrl,
                                      placeholder: '写一句餐后感想...',
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  CupertinoButton(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    color: AppColors.primary,
                                    onPressed: _busy ? null : _submitNote,
                                    child: const Text(
                                      '发送',
                                      style: TextStyle(fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
    );
  }
}

/// Monthly & Annual Retro Bistro Memory Share Card (PNG export via RepaintBoundary).
class MemoryShareCardSheet extends StatefulWidget {
  const MemoryShareCardSheet({super.key});

  @override
  State<MemoryShareCardSheet> createState() => _MemoryShareCardSheetState();
}

class _MemoryShareCardSheetState extends State<MemoryShareCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  bool _isMonthly = true;
  MemorySummary? _summary;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final now = DateTime.now();
      final year = '${now.year}';
      final month = _isMonthly ? now.month.toString().padLeft(2, '0') : null;
      final sum = await AppStateScope.read(context).backend.fetchMemorySummary(year: year, month: month);
      if (mounted) setState(() => _summary = sum);
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportPng() async {
    if (_exporting || _summary == null) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('卡片渲染中，请稍后再试');
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('图片生成失败');
      final bytes = byteData.buffer.asUint8List();
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: 'tablejo_memory_${_summary!.year}_${_summary!.month ?? 'annual'}.png',
              mimeType: 'image/png',
            ),
          ],
          text: '我的「一桌人」${_summary!.periodLabel}餐桌回忆录：共记录 ${_summary!.totalMeals} 顿饭、${_summary!.uniqueDishesCount} 道美味！',
        ),
      );
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sum = _summary;
    final bg = Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).padding.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('餐桌回忆分享卡', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.pop(context),
                  child: const Icon(CupertinoIcons.xmark_circle_fill, color: AppColors.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<bool>(
                backgroundColor: context.skin.segmentedTrackColor,
                thumbColor: context.skin.segmentedThumbColor,
                groupValue: _isMonthly,
                children: const {
                  true: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text('月度回忆卡', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                  false: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text('年度回忆录', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                },
                onValueChanged: (v) {
                  if (v != null && v != _isMonthly) {
                    setState(() => _isMonthly = v);
                    _load();
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            if (_loading || sum == null)
              const Padding(
                padding: EdgeInsets.all(36),
                child: CupertinoActivityIndicator(),
              )
            else
              RepaintBoundary(
                key: _cardKey,
                child: LinedPaperCard(
                  radius: 22,
                  borderColor: const Color(0xFFE6D7C3),
                  borderWidth: 1.4,
                  backgroundColor: const Color(0xFFFDF8F0),
                  padding: const EdgeInsets.fromLTRB(28, 22, 22, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3B2A1E),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'TABLEJO · ${sum.periodLabel}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFFFDF8F0),
                              ),
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            '一桌人回忆录',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF8C6239),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${sum.periodLabel}的烟火气',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF2B1E16),
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _statBlock('记录餐次', '${sum.totalMeals} 顿'),
                          const SizedBox(width: 10),
                          _statBlock('尝过菜品', '${sum.uniqueDishesCount} 道'),
                          const SizedBox(width: 10),
                          _statBlock('珍藏照片', '${sum.totalPhotos} 张'),
                        ],
                      ),
                      if (sum.topDishes.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          '最常上桌的拿手菜',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF8C6239)),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: sum.topDishes.take(4).map((d) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF4E9D8),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${d.name} · ${d.count}次',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF3B2A1E),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      if (sum.topCompanions.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          '最常同桌的人：${sum.topCompanions.take(3).map((c) => '${c.name} (${c.count}次)').join('、')}',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF5A4636), height: 1.4),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Divider(color: Color(0xFFE6D7C3)),
                      const SizedBox(height: 10),
                      const Row(
                        children: [
                          Text(
                            '为喜欢的人，留一双筷子',
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: Color(0xFF8C6239),
                            ),
                          ),
                          Spacer(),
                          Text(
                            '一桌人 · Tablejo',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF3B2A1E)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _shareCircleAction(
                  context,
                  icon: CupertinoIcons.share,
                  label: '保存 / 分享',
                  loading: _exporting,
                  onTap: _exportPng,
                ),
                const SizedBox(width: 40),
                _shareCircleAction(
                  context,
                  icon: CupertinoIcons.doc_on_doc,
                  label: '复制文字',
                  onTap: () {
                    if (sum == null) return;
                    final topText = sum.topDishes.isEmpty
                        ? ''
                        : '，最常上桌：${sum.topDishes.take(3).map((d) => d.name).join('、')}';
                    Clipboard.setData(
                      ClipboardData(
                        text: '我的「一桌人」${sum.periodLabel}餐桌回忆录：共记录 ${sum.totalMeals} 顿饭、${sum.uniqueDishesCount} 道美味$topText。',
                      ),
                    );
                    showAppToast(context, '已复制回忆文案');
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _shareCircleAction(
    BuildContext context, {
    required IconData icon,
    required String label,
    bool loading = false,
    required VoidCallback onTap,
  }) {
    final skin = context.skin;
    return TactilePress(
      onTap: loading ? null : onTap,
      semanticLabel: label,
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: skin.surfaceSoftColor,
              shape: BoxShape.circle,
              border: Border.all(color: skin.cardBorderColor, width: 0.8),
            ),
            child: loading
                ? const CupertinoActivityIndicator(radius: 9)
                : Icon(icon, size: 21, color: skin.inkColor),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: skin.secondaryInkColor),
          ),
        ],
      ),
    );
  }

  Widget _statBlock(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFEADBC8)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF8C6239))),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF2B1E16)),
            ),
          ],
        ),
      ),
    );
  }
}
