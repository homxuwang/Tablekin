import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import 'members_screen.dart';

/// This cart never touches AppState or the order API.
class GuestPreviewScreen extends StatefulWidget {
  const GuestPreviewScreen({super.key, required this.kitchenId});
  final int kitchenId;
  @override
  State<GuestPreviewScreen> createState() => _GuestPreviewScreenState();
}

class _GuestPreviewScreenState extends State<GuestPreviewScreen> {
  final _cart = <int, int>{};
  List<Dish> _menu = [];
  Kitchen? _kitchen;
  Map<int, DishAvailability> _stock = {};
  Map<String, String> _photos = {};
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    final backend = AppStateScope.read(context).backend;
    try {
      final id = widget.kitchenId;
      _kitchen = await backend.fetchKitchen(id);
      if (_kitchen == null) throw StateError('Missing kitchen');
      _menu = (await backend.fetchDishes(
        id,
        publicOnly: true,
      )).where((d) => d.isPublic).toList();
      _stock = await backend.fetchKitchenAvailability(id);
      final paths = _menu.map((d) => d.coverImage).whereType<String>().toList();
      if (paths.isNotEmpty) _photos = await backend.signImageUrls(paths);
    } catch (_) {
      _error = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String t(String en, String zh) => copyFor(context, en, zh);

  Future<void> _review() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(t('Sample order', '模拟订单')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in _menu)
              if ((_cart[d.id] ?? 0) > 0) Text('${_cart[d.id]} × ${d.name}'),
            const SizedBox(height: 12),
            Text(t('Nothing will be sent to the kitchen.', '不会向厨房发送订单。')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('Edit', '修改')),
          ),
          FilledButton(
            onPressed: () {
              setState(_cart.clear);
              Navigator.pop(ctx);
              showAppToast(
                context,
                t('Preview complete · No order sent', '模拟完成，未下单'),
              );
            },
            child: Text(t('Finish preview', '模拟确认')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _cart.values.fold(0, (a, b) => a + b);
    return Scaffold(
      appBar: AppBar(title: Text(t('Guest preview', '食客预览'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: Text(t('Could not load menu. Retry', '菜单加载失败，重试')),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  _kitchen!.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (_kitchen!.description.isNotEmpty)
                  Text(_kitchen!.description),
                const SizedBox(height: 8),
                Text(
                  t(
                    'Preview only. Your cart and orders won’t change.',
                    '仅供模拟，不影响真实购物车和订单。',
                  ),
                ),
                if (_kitchen!.isClosed) Text(t('Currently closed', '暂时打烊')),
                if (_kitchen!.isReservationOnly)
                  Text(t('Reservations only', '仅接受预约')),
                const Divider(),
                if (_menu.isEmpty)
                  Text(t('No dishes visible to guests yet.', '暂时没有对食客可见的菜品。')),
                for (final dish in _menu) _row(dish),
              ],
            ),
      bottomNavigationBar: _loading || _error || _menu.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: PrimaryPillButton(
                  label: total > 0
                      ? t('Review sample order · $total', '预览模拟订单 · $total')
                      : t('Invite friends', '邀请亲友'),
                  onPressed: total > 0
                      ? _review
                      : () => pushCupertino(
                          context,
                          MembersScreen(kitchenId: widget.kitchenId),
                        ),
                ),
              ),
            ),
    );
  }

  Widget _row(Dish d) {
    final count = _cart[d.id] ?? 0;
    final stock = _stock[d.id];
    final blocked =
        _kitchen!.isClosed || !d.isAvailable || stock?.blocked == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AppImage(
              source: _photos[d.coverImage],
              width: 48,
              height: 48,
              fallback: const SizedBox.square(
                dimension: 48,
                child: Icon(Icons.restaurant),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.name, style: Theme.of(context).textTheme.titleMedium),
                if (blocked)
                  Text(t('Unavailable', '暂无供应'))
                else if (d.isSignature)
                  Text(t('House favorite', '招牌菜')),
              ],
            ),
          ),
          if (count > 0) ...[
            IconButton(
              tooltip: t('Remove', '减少'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => setState(() => _cart[d.id] = count - 1),
            ),
            Text('$count'),
          ],
          IconButton(
            tooltip: t('Add', '添加'),
            icon: const Icon(Icons.add_circle),
            onPressed: blocked || count >= (stock?.canMake ?? 99)
                ? null
                : () => setState(() => _cart[d.id] = count + 1),
          ),
        ],
      ),
    );
  }
}
