import 'dart:ui' as ui;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import '../widgets/sticker_art.dart';
import 'food_memories_screen.dart';

DateTime startOfWeekMonday(DateTime date) {
  final normalized = DateTime(date.year, date.month, date.day);
  return normalized.subtract(Duration(days: normalized.weekday - 1));
}

/// Nosh-inspired Weekly Table Report (`餐桌周报`) with golden-bordered
/// loose-leaf card, tilted 7-day check-in panel, rules modal, PNG export,
/// and Year/Month archive grid.
class WeeklyTableReportScreen extends StatefulWidget {
  final DateTime? initialWeekStart;

  const WeeklyTableReportScreen({super.key, this.initialWeekStart});

  @override
  State<WeeklyTableReportScreen> createState() =>
      _WeeklyTableReportScreenState();
}

class _WeeklyTableReportScreenState extends State<WeeklyTableReportScreen> {
  final GlobalKey _cardKey = GlobalKey();
  late DateTime _weekStart;
  late int _archiveYear;
  bool _showArchive = false;
  bool _loading = true;
  bool _exporting = false;
  List<MealMemory> _memories = [];
  List<KitchenOrder> _orders = [];

  @override
  void initState() {
    super.initState();
    _weekStart = startOfWeekMonday(widget.initialWeekStart ?? DateTime.now());
    _archiveYear = _weekStart.year;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final backend = AppStateScope.read(context).backend;
    List<MealMemory> memories = const [];
    List<KitchenOrder> orders = const [];
    try {
      memories = await backend.fetchMemories();
    } catch (_) {}
    try {
      orders = await backend.fetchMyOrders();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _memories = memories;
      _orders = orders;
      _loading = false;
    });
  }

  Set<String> _allRecordedDates() {
    final dates = <String>{};
    for (final m in _memories) {
      if (m.memoryDate.length >= 10) dates.add(m.memoryDate.substring(0, 10));
    }
    for (final o in _orders) {
      if (o.status == 'cancelled' || o.status == 'rejected') continue;
      if (o.orderDate.length >= 10) {
        dates.add(o.orderDate.substring(0, 10));
      } else {
        dates.add(formatDateIso(o.createdAt));
      }
    }
    return dates;
  }

  ({
    int recordedDays,
    int totalMeals,
    List<({String name, int count})> topDishes,
    List<String> kitchens,
    List<String> companions,
    List<bool> dayChecks,
  }) _statsForWeek(DateTime monday) {
    final sunday = monday.add(const Duration(days: 6));
    final startIso = formatDateIso(monday);
    final endIso = formatDateIso(sunday);

    final weekMemories = _memories.where((m) {
      final d = m.memoryDate.length >= 10 ? m.memoryDate.substring(0, 10) : '';
      return d.compareTo(startIso) >= 0 && d.compareTo(endIso) <= 0;
    }).toList();

    final weekOrders = _orders.where((o) {
      if (o.status == 'cancelled' || o.status == 'rejected') return false;
      final d = o.orderDate.length >= 10
          ? o.orderDate.substring(0, 10)
          : formatDateIso(o.createdAt);
      return d.compareTo(startIso) >= 0 && d.compareTo(endIso) <= 0;
    }).toList();

    final recorded = <String>{};
    final dishCounts = <String, int>{};
    final kitchenSet = <String>{};
    final companionSet = <String>{};

    for (final m in weekMemories) {
      if (m.memoryDate.length >= 10) recorded.add(m.memoryDate.substring(0, 10));
      if (m.kitchenName.isNotEmpty) kitchenSet.add(m.kitchenName);
      for (final d in m.dishes) {
        final name = d.dishName.trim();
        if (name.isNotEmpty) dishCounts[name] = (dishCounts[name] ?? 0) + 1;
      }
      for (final p in m.participants) {
        final name = p.displayName.trim();
        if (name.isNotEmpty) companionSet.add(name);
      }
    }
    for (final o in weekOrders) {
      final d = o.orderDate.length >= 10
          ? o.orderDate.substring(0, 10)
          : formatDateIso(o.createdAt);
      recorded.add(d);
      if (o.kitchenName.isNotEmpty) kitchenSet.add(o.kitchenName);
      for (final item in o.items) {
        final name = item.dishName.trim();
        if (name.isNotEmpty) {
          dishCounts[name] = (dishCounts[name] ?? 0) + item.quantity;
        }
      }
    }

    final sortedDishes = dishCounts.entries
        .map((e) => (name: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    final dayChecks = List.generate(7, (i) {
      final iso = formatDateIso(monday.add(Duration(days: i)));
      return recorded.contains(iso);
    });

    return (
      recordedDays: dayChecks.where((e) => e).length,
      totalMeals: weekMemories.length + weekOrders.length,
      topDishes: sortedDishes,
      kitchens: kitchenSet.toList(),
      companions: companionSet.toList(),
      dayChecks: dayChecks,
    );
  }

  String _weekBadgeLabel(DateTime monday) {
    final currentMonday = startOfWeekMonday(DateTime.now());
    if (formatDateIso(monday) == formatDateIso(currentMonday)) {
      return copyFor(context, 'This week', '本周');
    }
    final sunday = monday.add(const Duration(days: 6));
    String fmt(DateTime d) =>
        '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
    return '${fmt(monday)} - ${fmt(sunday)}';
  }

  void _showRulesDialog() {
    final skin = context.skin;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: skin.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                copyFor(context, 'Weekly Report Rules', '周报规则'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: skin.inkColor,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                copyFor(
                  context,
                  'Every order you place and every food memory you save automatically lights up that day in your weekly report. Keep logging to build a richer table recap.',
                  '每周的点单和美食回忆都会自动点亮对应日期。记录越完整，下周生成的餐桌周报越丰富、越有烟火气。',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: skin.secondaryInkColor,
                ),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(
                label: copyFor(context, 'Got it', '我知道了'),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportWeeklyCard() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _cardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('卡片渲染中，请稍后再试');
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('图片生成失败');
      final bytes = byteData.buffer.asUint8List();
      final stats = _statsForWeek(_weekStart);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: 'tablejo_weekly_${formatDateIso(_weekStart)}.png',
              mimeType: 'image/png',
            ),
          ],
          text:
              '我的「一桌人」餐桌周报（${_weekBadgeLabel(_weekStart)}）：已记录 ${stats.recordedDays} 天、${stats.totalMeals} 顿饭！',
        ),
      );
    } catch (e) {
      if (mounted) showAppToast(context, '分享卡片生成失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<int> _availableArchiveYears() {
    final years = <int>{DateTime.now().year, _weekStart.year};
    for (final iso in _allRecordedDates()) {
      final y = int.tryParse(iso.substring(0, 4));
      if (y != null) years.add(y);
    }
    final list = years.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      appBar: AppBar(
        title: _showArchive
            ? _buildArchiveYearDropdown()
            : Text(copyFor(context, 'Weekly Report', '餐桌周报')),
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back),
          onPressed: () {
            if (_showArchive) {
              setState(() => _showArchive = false);
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
        actions: [
          if (!_showArchive) ...[
            IconButton(
              tooltip: copyFor(context, 'Share', '分享周报'),
              onPressed: _exporting ? null : _exportWeeklyCard,
              icon: const Icon(CupertinoIcons.share, size: 19),
            ),
            IconButton(
              key: const ValueKey('weekly.archive_btn'),
              tooltip: copyFor(context, 'Past reports', '往期周报'),
              onPressed: () => setState(() => _showArchive = true),
              icon: const Icon(CupertinoIcons.calendar, size: 20),
            ),
          ],
        ],
      ),
      body: SkinPaperBackground(
        child: _loading
            ? const Center(child: CupertinoActivityIndicator())
            : (_showArchive ? _buildArchiveView() : _buildReportView(skin)),
      ),
    );
  }

  Widget _buildArchiveYearDropdown() {
    final years = _availableArchiveYears();
    final skin = context.skin;
    return PopupMenuButton<int>(
      initialValue: _archiveYear,
      color: skin.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: skin.cardBorderColor),
      ),
      onSelected: (y) => setState(() => _archiveYear = y),
      itemBuilder: (_) => years
          .map(
            (y) => PopupMenuItem<int>(
              value: y,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$y',
                      style: TextStyle(
                        fontWeight:
                            y == _archiveYear ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (y == _archiveYear)
                    Icon(CupertinoIcons.checkmark_alt, size: 16, color: skin.inkColor),
                ],
              ),
            ),
          )
          .toList(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$_archiveYear',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: skin.inkColor,
            ),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_down, size: 14, color: skin.mutedInkColor),
        ],
      ),
    );
  }

  Widget _buildReportView(AppSkinData skin) {
    final stats = _statsForWeek(_weekStart);
    final isZh = useChinese(context);
    final weekdays = isZh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    const goldBorder = Color(0xFFF2B949);

    return RefreshIndicator(
      color: goldBorder,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          RepaintBoundary(
            key: _cardKey,
            child: LinedPaperCard(
              borderColor: goldBorder,
              borderWidth: 2.4,
              radius: 24,
              padding: const EdgeInsets.fromLTRB(26, 20, 20, 24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1FF2B949),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: goldBorder.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _weekBadgeLabel(_weekStart),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: skin.isDark
                                ? const Color(0xFFF6CB6F)
                                : const Color(0xFFB57814),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Tablejo Weekly',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          color: skin.mutedInkColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text(
                    stats.totalMeals == 0
                        ? copyFor(
                            context,
                            'Log what you eat,\none meal at a time',
                            '吃了什么，随手记下来',
                          )
                        : copyFor(
                            context,
                            '${stats.totalMeals} meals,\n${stats.topDishes.length} dishes this week',
                            '本周共开饭 ${stats.totalMeals} 顿，尝了 ${stats.topDishes.length} 道美味',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      height: 1.35,
                      color: skin.inkColor,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Tilted white sticky-note 7-day check-in panel
                  Transform.rotate(
                    angle: -0.02,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                      decoration: BoxDecoration(
                        color: skin.surfaceColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: skin.cardBorderColor,
                          width: 0.9,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1226211D),
                            blurRadius: 14,
                            offset: Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                copyFor(
                                  context,
                                  '${stats.recordedDays} days logged this week',
                                  '本周已记录 ${stats.recordedDays} 天',
                                ),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: skin.inkColor,
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                key: const ValueKey('weekly.rules_btn'),
                                behavior: HitTestBehavior.opaque,
                                onTap: _showRulesDialog,
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    CupertinoIcons.info,
                                    size: 15,
                                    color: skin.mutedInkColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: List.generate(7, (i) {
                              final checked = stats.dayChecks[i];
                              return Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      weekdays[i],
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: checked
                                            ? skin.inkColor
                                            : skin.mutedInkColor,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      width: 24,
                                      height: 24,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: checked
                                            ? goldBorder
                                            : Colors.transparent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: checked
                                              ? goldBorder
                                              : skin.mutedInkColor
                                                  .withValues(alpha: 0.35),
                                          width: checked ? 1.5 : 1.1,
                                        ),
                                      ),
                                      child: checked
                                          ? const Icon(
                                              CupertinoIcons.checkmark_alt,
                                              size: 14,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (stats.topDishes.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      copyFor(context, 'Top dishes this week', '本周上桌美味'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: skin.secondaryInkColor,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: stats.topDishes.take(6).map((d) {
                        return SmallTag(
                          label: d.count > 1 ? '${d.name} ×${d.count}' : d.name,
                          bg: skin.surfaceColor,
                          fg: skin.inkColor,
                        );
                      }).toList(),
                    ),
                  ],

                  if (stats.kitchens.isNotEmpty ||
                      stats.companions.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      [
                        if (stats.kitchens.isNotEmpty)
                          '常逛厨房：${stats.kitchens.take(3).join('、')}',
                        if (stats.companions.isNotEmpty)
                          '同桌亲友：${stats.companions.take(3).join('、')}',
                      ].join(' · '),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: skin.secondaryInkColor,
                        height: 1.5,
                      ),
                    ),
                  ],

                  const SizedBox(height: 26),
                  if (stats.totalMeals == 0)
                    Center(
                      child: SizedBox(
                        width: 156,
                        child: GhostPillButton(
                          key: const ValueKey('weekly.go_record'),
                          label: copyFor(context, 'Go log a meal', '去记录'),
                          onPressed: () => pushCupertino(
                            context,
                            const FoodMemoriesScreen(),
                          ),
                        ),
                      ),
                    )
                  else
                    Center(
                      child: Text(
                        '一桌人 · 为喜欢的人，留一双筷子',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontStyle: FontStyle.italic,
                          color: skin.mutedInkColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 26),
          // Dual circular share & archive actions (nosh screenshot 3 panel 7)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _roundActionButton(
                skin: skin,
                icon: _exporting
                    ? null
                    : CupertinoIcons.share,
                loading: _exporting,
                label: copyFor(context, 'Share Card', '分享周报卡'),
                onTap: _exportWeeklyCard,
              ),
              const SizedBox(width: 40),
              _roundActionButton(
                skin: skin,
                icon: CupertinoIcons.calendar,
                label: copyFor(context, 'Archive', '往期周报'),
                onTap: () => setState(() => _showArchive = true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roundActionButton({
    required AppSkinData skin,
    IconData? icon,
    bool loading = false,
    required String label,
    required VoidCallback onTap,
  }) {
    return TactilePress(
      onTap: loading ? null : onTap,
      semanticLabel: label,
      child: Column(
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: skin.surfaceColor,
              shape: BoxShape.circle,
              border: Border.all(color: skin.cardBorderColor, width: 0.9),
              boxShadow: skin.pillShadows,
            ),
            child: loading
                ? const CupertinoActivityIndicator(radius: 9)
                : Icon(icon, size: 22, color: skin.inkColor),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: skin.secondaryInkColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveView() {
    final skin = context.skin;
    final recordedDates = _allRecordedDates();
    final monthNamesZh = const [
      '一月', '二月', '三月', '四月', '五月', '六月',
      '七月', '八月', '九月', '十月', '十一月', '十二月',
    ];
    final currentMonday = startOfWeekMonday(DateTime.now());

    // Build weeks grouped by month for `_archiveYear`
    final weeksByMonth = <int, List<DateTime>>{};
    final firstDay = DateTime(_archiveYear, 1, 1);
    final lastDay = DateTime(_archiveYear, 12, 31);
    var cursor = startOfWeekMonday(firstDay);
    while (!cursor.isAfter(lastDay)) {
      final repDate = cursor.add(const Duration(days: 3));
      final month = repDate.year == _archiveYear ? repDate.month : (cursor.year == _archiveYear ? cursor.month : 12);
      if (repDate.year == _archiveYear || cursor.year == _archiveYear) {
        final hasRecords = List.generate(7, (i) => formatDateIso(cursor.add(Duration(days: i)))).any(recordedDates.contains);
        final isCurrentWeek = formatDateIso(cursor) == formatDateIso(currentMonday);
        if (hasRecords || isCurrentWeek) {
          weeksByMonth.putIfAbsent(month, () => []).add(cursor);
        }
      }
      cursor = cursor.add(const Duration(days: 7));
    }

    final sortedMonths = weeksByMonth.keys.toList()..sort((a, b) => b.compareTo(a));

    if (sortedMonths.isEmpty) {
      return Center(
        child: EmptyStateView(
          icon: CupertinoIcons.calendar,
          title: '$_archiveYear 年还没有周报记录',
          subtitle: '去点一顿饭或记一篇美食回忆，每周都会自动生成餐桌周报。',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
      children: [
        for (final month in sortedMonths) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 10),
            child: Text(
              useChinese(context) ? monthNamesZh[month - 1] : '$_archiveYear-${month.toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: skin.isDark ? const Color(0xFFD5BC9C) : const Color(0xFF7A563B),
              ),
            ),
          ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.92,
            ),
            itemCount: weeksByMonth[month]!.length,
            itemBuilder: (_, idx) {
              final monday = weeksByMonth[month]![idx];
              final stats = _statsForWeek(monday);
              final isCurrent = formatDateIso(monday) == formatDateIso(currentMonday);
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _weekStart = monday;
                    _showArchive = false;
                  });
                },
                child: LinedPaperCard(
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                  borderColor: isCurrent ? const Color(0xFFF2B949) : null,
                  borderWidth: isCurrent ? 1.8 : 1.0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _weekBadgeLabel(monday),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isCurrent ? const Color(0xFFB57814) : skin.secondaryInkColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        stats.totalMeals == 0
                            ? '吃了什么，\n随手记下来'
                            : '已记录 ${stats.recordedDays} 天\n${stats.totalMeals} 顿饭',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                          color: stats.totalMeals == 0
                              ? skin.mutedInkColor
                              : skin.inkColor,
                        ),
                      ),
                      const Spacer(),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Opacity(
                          opacity: stats.totalMeals == 0 ? 0.35 : 0.85,
                          child: const HandDrawnSticker(
                            glyph: StickerGlyph.riceBowl,
                            size: 32,
                            angle: 0.08,
                            showDieCutBadge: false,
                          ),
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
    );
  }
}
