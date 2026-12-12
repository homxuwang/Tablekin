import 'package:material_ui/material_ui.dart';

import '../services/kitchen_backend.dart';
import '../state/app_state.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import 'guest_preview_screen.dart';

const _packs = [
  (
    'Weekend brunch',
    '周末早午餐',
    [
      ('Avocado toast', '牛油果吐司'),
      ('Pancakes', '松饼'),
      ('Fruit salad', '水果沙拉'),
      ('Shakshuka', '北非蛋'),
    ],
  ),
  (
    'Family favorites',
    '家常小馆',
    [
      ('Tomato & eggs', '番茄炒蛋'),
      ('Mapo tofu', '麻婆豆腐'),
      ('Fried rice', '炒饭'),
      ('Dumplings', '饺子'),
    ],
  ),
  (
    'Dinner party',
    '朋友聚餐',
    [
      ('Roast chicken', '烤鸡'),
      ('Pesto pasta', '青酱意面'),
      ('Veggie tacos', '蔬菜塔可'),
      ('Tiramisu', '提拉米苏'),
    ],
  ),
];

List<String> newDishNames(Iterable<String> names, Iterable<String> existing) {
  final used = existing.map((name) => name.trim().toLowerCase()).toSet();
  return names
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty && used.add(name.toLowerCase()))
      .toList();
}

/// Re-read before each attempt so a partial save or lost reply can be retried.
Future<int> addMenuItems(
  KitchenBackend backend,
  int kitchenId,
  List<String> names,
  ValueChanged<int> onSaved,
) async {
  final existing = await backend.fetchDishes(kitchenId);
  final pending = newDishNames(names, existing.map((dish) => dish.name));
  var count = 0;
  for (final name in pending) {
    await backend.createDish(kitchenId: kitchenId, name: name);
    onSaved(++count);
  }
  return count;
}

class QuickMenuScreen extends StatefulWidget {
  const QuickMenuScreen({super.key, required this.kitchenId});
  final int kitchenId;
  @override
  State<QuickMenuScreen> createState() => _QuickMenuScreenState();
}

class _QuickMenuScreenState extends State<QuickMenuScreen> {
  final _selected = <String>{};
  String _input = '';
  int _saved = 0;
  bool _busy = false;
  bool _failed = false;
  bool _done = false;

  Future<void> _save(List<String> names) async {
    if (_busy || names.isEmpty || names.length > 30) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final state = AppStateScope.read(context);
    try {
      final prior = _saved;
      await addMenuItems(state.backend, widget.kitchenId, names, (count) {
        if (mounted) setState(() => _saved = prior + count);
      });
      _done = true;
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        state.bumpDataVersion();
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => copyFor(context, en, zh);
    final names = newDishNames([..._selected, ..._input.split('\n')], const []);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(t('Quick menu', '快速建菜单'))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_done) ...[
                const Icon(Icons.check_circle_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  t('Menu saved · $_saved new dishes', '菜单已保存 · 新增 $_saved 道菜'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                PrimaryPillButton(
                  label: t('Preview as a guest', '预览朋友看到的菜单'),
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          GuestPreviewScreen(kitchenId: widget.kitchenId),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(t('Done', '完成')),
                ),
              ] else ...[
                Text(
                  t('Pick your specialties', '选几道拿手菜'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  t(
                    'New dishes will be visible to guests. Existing names are skipped.',
                    '新菜会展示给食客，已有同名菜会跳过。',
                  ),
                ),
                IgnorePointer(
                  ignoring: _busy,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final pack in _packs) ...[
                        const SizedBox(height: 18),
                        Text(
                          t(pack.$1, pack.$2),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final pair in pack.$3)
                              _chip(t(pair.$1, pair.$2)),
                          ],
                        ),
                      ],
                      const SizedBox(height: 20),
                      TextField(
                        minLines: 3,
                        maxLines: 6,
                        readOnly: _busy,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          labelText: t('Paste one dish per line', '粘贴菜名，每行一道'),
                          hintText: t('Garlic bread\nLemon tart', '红烧肉\n酸辣土豆丝'),
                        ),
                        onChanged: (value) => setState(() => _input = value),
                      ),
                    ],
                  ),
                ),
                if (names.length > 30)
                  Text(t('Add up to 30 at a time.', '一次最多添加 30 道菜。')),
                if (_failed)
                  InfoBanner(
                    message: t(
                      'Saved $_saved. Retry to add the rest.',
                      '已保存 $_saved 道，重试会跳过已保存的菜。',
                    ),
                  ),
                const SizedBox(height: 18),
                PrimaryPillButton(
                  label: _busy
                      ? t('Saved $_saved', '已保存 $_saved 道')
                      : t(
                          'Add to menu · ${names.length}',
                          '加入菜单 · ${names.length}',
                        ),
                  onPressed: _busy || names.isEmpty || names.length > 30
                      ? null
                      : () => _save(names),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String name) => FilterChip(
    label: Text(name),
    selected: _selected.contains(name),
    onSelected: (on) => setState(() {
      if (on) {
        _selected.add(name);
      } else {
        _selected.remove(name);
      }
    }),
  );
}
