import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'dish_detail_screen.dart';
import 'menu_screen.dart';

/// Displays rating & dish statistics for either:
/// - a single kitchen when [kitchenId] is provided, or
/// - all visible kitchens globally when [kitchenId] is null.
class StatsScreen extends StatefulWidget {
  final int? kitchenId;
  final String? kitchenName;

  const StatsScreen({super.key, this.kitchenId, this.kitchenName});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int _segment = 0; // global mode: 0 = kitchens, 1 = dishes
  List<KitchenRatingSummary> _kitchenStats = [];
  List<DishStats> _dishStats = [];
  bool _loading = true;
  String? _error;

  bool get _isSingleKitchen => widget.kitchenId != null;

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
      final allKitchens = await backend.fetchAllKitchenStats();
      final dishes = await backend.fetchDishStats(kitchenId: widget.kitchenId);
      if (!mounted) return;
      setState(() {
        _kitchenStats = _isSingleKitchen
            ? allKitchens.where((k) => k.kitchenId == widget.kitchenId).toList()
            : allKitchens;
        _dishStats = dishes;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isSingleKitchen
        ? (widget.kitchenName != null ? '${widget.kitchenName} · 统计' : '菜品与评分统计')
        : '评分统计';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 44),
                children: [
                  if (_error != null) InfoBanner(message: _error!),
                  _buildSummaryHeader(),
                  if (!_isSingleKitchen) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<int>(
                        backgroundColor: context.skin.segmentedTrackColor,
                        thumbColor: context.skin.segmentedThumbColor,
                        groupValue: _segment,
                        children: {
                          0: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              AppConfig.enablePublicKitchens ? '所有厨房' : '亲友厨房',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                          1: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Text('全部菜品', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) setState(() => _segment = v);
                        },
                      ),
                    ),
                  ],
                  if (!_isSingleKitchen && _segment == 0) ...[
                    SectionHeader(title: '厨房星级统计 · ${_kitchenStats.length}'),
                    if (_kitchenStats.isEmpty)
                      const EmptyStateView(icon: CupertinoIcons.chart_bar, title: '暂无厨房统计')
                    else
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < _kitchenStats.length; i++) ...[
                              if (i > 0) const Divider(indent: 16),
                              _buildKitchenStatRow(_kitchenStats[i], i + 1),
                            ],
                          ],
                        ),
                      ),
                  ] else ...[
                    SectionHeader(title: _isSingleKitchen ? '菜品评分与点单 · ${_dishStats.length}' : '菜品星级统计 · ${_dishStats.length}'),
                    if (_dishStats.isEmpty)
                      const EmptyStateView(icon: CupertinoIcons.star, title: '暂无菜品统计')
                    else
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < _dishStats.length; i++) ...[
                              if (i > 0) const Divider(indent: 16),
                              _buildDishStatRow(_dishStats[i], i + 1),
                            ],
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryHeader() {
    if (_isSingleKitchen) {
      final summary = _kitchenStats.firstOrNull;
      final totalPortions = _dishStats.fold<int>(0, (s, d) => s + d.orderCount);
      return AppCard(
        child: Row(
          children: [
            _metricCell(summary?.avgText ?? '--', '综合均分'),
            _verticalDivider(),
            _metricCell('${summary?.ratingCount ?? 0}', '累计评分'),
            _verticalDivider(),
            _metricCell('$totalPortions', '点单份数'),
          ],
        ),
      );
    }

    final totalRatings = _kitchenStats.fold<int>(0, (s, k) => s + k.ratingCount);
    final weightedSum = _kitchenStats.fold<double>(0, (s, k) => s + k.avgScore * k.ratingCount);
    final overallAvg = totalRatings > 0 ? (weightedSum / totalRatings).toStringAsFixed(1) : '--';

    return AppCard(
      child: Row(
        children: [
          _metricCell(overallAvg, '全厨房均分'),
          _verticalDivider(),
          _metricCell('${_kitchenStats.length}', '厨房总数'),
          _verticalDivider(),
          _metricCell('$totalRatings', '累计评分'),
        ],
      ),
    );
  }

  Widget _metricCell(String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _verticalDivider() {
    return Container(width: 0.7, height: 32, color: AppColors.border);
  }

  Widget _buildKitchenStatRow(KitchenRatingSummary item, int rank) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: SizedBox(
        width: 24,
        child: Text(
          '$rank',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: rank <= 3 ? FontWeight.w700 : FontWeight.w500,
            color: rank <= 3 ? AppColors.textPrimary : AppColors.textMuted,
          ),
        ),
      ),
      title: Text(item.kitchenName, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
      subtitle: Text(
        '${item.dishCount} 道菜 · ${item.ratingCount} 次评分 · ${item.totalOrders} 单',
        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.star_fill, size: 13, color: AppColors.textPrimary),
          const SizedBox(width: 4),
          Text(
            item.avgText,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textMuted),
        ],
      ),
      onTap: () => pushCupertino(context, MenuScreen(kitchenId: item.kitchenId)),
    );
  }

  Widget _buildDishStatRow(DishStats item, int rank) {
    final subtitleParts = <String>[
      if (!_isSingleKitchen && item.kitchenName.isNotEmpty) item.kitchenName,
      '${item.ratingCount} 次评分',
      '被点 ${item.orderCount} 份',
    ];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: SizedBox(
        width: 24,
        child: Text(
          '$rank',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: rank <= 3 ? FontWeight.w700 : FontWeight.w500,
            color: rank <= 3 ? AppColors.textPrimary : AppColors.textMuted,
          ),
        ),
      ),
      title: Text(item.dishName, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
      subtitle: Text(
        subtitleParts.join(' · '),
        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.star_fill, size: 13, color: AppColors.textPrimary),
          const SizedBox(width: 4),
          Text(
            item.avgText,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textMuted),
        ],
      ),
      onTap: () => pushCupertino(context, DishDetailScreen(dishId: item.dishId)),
    );
  }
}
