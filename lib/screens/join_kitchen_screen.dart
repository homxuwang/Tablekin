import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'menu_screen.dart';

class JoinKitchenScreen extends StatefulWidget {
  final String initialCode;

  const JoinKitchenScreen({super.key, this.initialCode = ''});

  @override
  State<JoinKitchenScreen> createState() => _JoinKitchenScreenState();
}

class _JoinKitchenScreenState extends State<JoinKitchenScreen> {
  late final TextEditingController _codeCtrl;
  final _nickCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController(text: widget.initialCode);
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nickCtrl.dispose();
    super.dispose();
  }

  String _extractInviteCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    // Support pasting full invite URLs like https://.../invite/CODE, /k/CODE, or tablekin://join?code=CODE
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.hasScheme || trimmed.contains('/'))) {
      final qCode = uri.queryParameters['code'];
      if (qCode != null && qCode.trim().isNotEmpty) return qCode.trim().toUpperCase();
      if (uri.pathSegments.length >= 2) {
        final idx = uri.pathSegments.indexWhere((s) => s == 'invite' || s == 'k');
        if (idx >= 0 && idx + 1 < uri.pathSegments.length) {
          return uri.pathSegments[idx + 1].trim().toUpperCase();
        }
      }
    }
    return trimmed.toUpperCase();
  }

  Future<void> _submit() async {
    final code = _extractInviteCode(_codeCtrl.text);
    if (code.isEmpty) {
      setState(() => _error = '请输入邀请码或粘贴邀请链接');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final state = AppStateScope.read(context);
      final kitchen = await state.backend.joinKitchenByCode(
        code,
        nickname: _nickCtrl.text.trim(),
      );
      await state.refreshBadges();
      if (!mounted) return;
      showAppToast(context, '已加入「${kitchen.name}」');
      Navigator.of(context).pushReplacement(
        CupertinoPageRoute(builder: (_) => MenuScreen(kitchenId: kitchen.id)),
      );
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = !AppStateScope.of(context).isCloud;
    return Scaffold(
      appBar: AppBar(title: const Text('加入朋友的厨房')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) InfoBanner(message: _error!),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '输入邀请码或粘贴邀请链接',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                const Text(
                  '食客邀请码可浏览授权菜单并点菜；共同主厨邀请码可一起打理菜单、食材与接单。',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.5),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: '邀请码或邀请链接',
                    hintText: '例如：MING2026 或 https://.../invite/MING2026',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nickCtrl,
                  maxLength: 12,
                  decoration: const InputDecoration(
                    labelText: '你在厨房里的称呼（选填）',
                    hintText: '例如：小明、表姐',
                    counterText: '',
                  ),
                ),
                if (isDemo) ...[
                  const SizedBox(height: 10),
                  const Text(
                    '示例邀请码：MING2026 / RAIN6666',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
                const SizedBox(height: 18),
                PrimaryPillButton(
                  label: '加入厨房',
                  loading: _submitting,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
