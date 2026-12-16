import 'dart:convert';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import 'sticker_art.dart';

void showAppToast(BuildContext context, String message, {bool isError = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            isError ? CupertinoIcons.exclamationmark_circle_fill : CupertinoIcons.checkmark_circle_fill,
            color: isError ? AppColors.danger : Colors.white,
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      ),
      duration: Duration(seconds: isError ? 3 : 2),
    ),
  );
}

Future<T?> pushCupertino<T>(BuildContext context, Widget page) {
  return Navigator.of(context).push<T>(
    CupertinoPageRoute<T>(builder: (_) => page),
  );
}

/// Result of the native iOS cover image action sheet.
class PickedCoverResult {
  final Uint8List? bytes;
  final String? filename;
  final bool removed;

  const PickedCoverResult({this.bytes, this.filename, this.removed = false});
}

/// Shows a native iOS ActionSheet to pick a custom kitchen cover from Photo Library or Camera.
Future<PickedCoverResult?> pickKitchenCoverSheet(
  BuildContext context, {
  bool hasExisting = false,
}) async {
  final action = await showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('设置厨房封面'),
      actions: [
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, 'gallery'),
          child: const Text('从相册选择'),
        ),
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, 'camera'),
          child: const Text('拍摄照片'),
        ),
        if (hasExisting)
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'remove'),
            child: const Text('移除当前封面'),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(ctx),
        child: const Text('取消'),
      ),
    ),
  );

  if (action == null) return null;
  if (action == 'remove') return const PickedCoverResult(removed: true);

  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    imageQuality: 82,
  );
  if (picked == null) return null;
  final bytes = await picked.readAsBytes();
  return PickedCoverResult(bytes: bytes, filename: picked.name);
}

/// Unified image renderer supporting both remote HTTPS URLs and local base64 data URIs.
class AppImage extends StatelessWidget {
  final String? source;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget fallback;

  const AppImage({
    super.key,
    required this.source,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    required this.fallback,
  });

  static final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};

  static Uint8List? _decodeDataUri(String uri) {
    final cached = _memoryCache[uri];
    if (cached != null) return cached;
    final comma = uri.indexOf(',');
    if (comma < 0) return null;
    try {
      final bytes = base64Decode(uri.substring(comma + 1));
      if (_memoryCache.length > 48) {
        _memoryCache.remove(_memoryCache.keys.first);
      }
      _memoryCache[uri] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final src = source;
    if (src == null || src.isEmpty) return fallback;

    if (src.startsWith('data:image/')) {
      final bytes = _decodeDataUri(src);
      if (bytes == null) return fallback;
      return Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    if (src.startsWith('http://') || src.startsWith('https://')) {
      return Image.network(
        src,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return fallback;
  }
}

/// Zero-jitter tactile press feedback wrapper (80-120ms opacity transition, no layout shift,
/// respects reduced-motion accessibility setting).
class TactilePress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool haptic;

  const TactilePress({
    super.key,
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.haptic = true,
  });

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v || !mounted) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget content = AnimatedOpacity(
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 100),
      curve: Curves.easeOut,
      opacity: (_pressed && enabled) ? 0.72 : 1.0,
      child: widget.child,
    );

    if (enabled) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: () {
          if (widget.haptic) HapticFeedback.selectionClick();
          widget.onTap!();
        },
        child: content,
      );
    }

    if (widget.semanticLabel != null) {
      return Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel,
        child: content,
      );
    }
    return content;
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Border? border;
  final double radius;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final BorderSide side = border != null
        ? border!.top
        : BorderSide(
            color: skin.cardBorderColor,
            width: skin.cardBorderWidth,
          );
    final shadows = skin.cardShadows;
    final card = Container(
      decoration: BoxDecoration(
        color: color ?? skin.surfaceColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.fromBorderSide(side),
        boxShadow: shadows,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );

    if (onTap == null) return card;
    return TactilePress(
      onTap: onTap,
      child: card,
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(2, 24, 2, 10),
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (skin.isSticker) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: skin.accentColor,
                shape: BoxShape.circle,
                border: Border.all(color: skin.cardBorderColor, width: 1.2),
              ),
            ),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: skin.isSticker ? FontWeight.w700 : FontWeight.w600,
                color: skin.isSticker ? skin.inkColor : skin.secondaryInkColor,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final OrderStatusInfo status;

  const StatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final bool highlight = status.tone == OrderTone.wait || status.tone == OrderTone.doing;
    final Color dotColor = switch (status.tone) {
      OrderTone.wait || OrderTone.doing => skin.accentColor,
      OrderTone.done => AppColors.olive,
      OrderTone.ack => skin.inkColor,
      OrderTone.off => skin.mutedInkColor,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: skin.surfaceSoftColor,
        borderRadius: BorderRadius.circular(999),
        border: skin.isSticker
            ? Border.all(color: skin.pillBorderColor, width: 1.2)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            status.text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: highlight ? skin.inkColor : skin.secondaryInkColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Editorial kitchen cover image with warm retro-bistro fallback when no photo is uploaded.
class KitchenCoverBanner extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double height;
  final BorderRadius? borderRadius;
  final Color? accentBg;

  const KitchenCoverBanner({
    super.key,
    required this.imageUrl,
    required this.name,
    this.height = 148,
    this.borderRadius,
    this.accentBg,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = context.skin;
    final initial = name.trim().isEmpty ? '厨' : name.trim().substring(0, 1);
    final gradStart = skin.isSticker
        ? (isDark ? const Color(0xFF2E2A24) : const Color(0xFFF6EFE1))
        : (isDark ? const Color(0xFF23211E) : const Color(0xFFF5F2EB));
    final gradEnd = skin.isSticker
        ? (isDark ? const Color(0xFF24201C) : const Color(0xFFEDE2CE))
        : (isDark ? const Color(0xFF1A1917) : const Color(0xFFEBE6DC));
    const stickerPool = [
      StickerGlyph.steamingPot,
      StickerGlyph.riceBowl,
      StickerGlyph.chefHat,
    ];
    final glyph = stickerPool[name.hashCode.abs() % stickerPool.length];
    final hasImage = imageUrl != null && imageUrl!.isNotEmpty;
    final content = SizedBox(
      width: double.infinity,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AppImage(
            source: imageUrl,
            width: double.infinity,
            height: height,
            fit: BoxFit.cover,
            fallback: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [gradStart, gradEnd],
                ),
              ),
              child: SkinPaperBackground(
                child: Stack(
                  children: [
                    Positioned(
                      right: -12,
                      bottom: -22,
                      child: Text(
                        initial,
                        style: TextStyle(
                          fontSize: height * 0.85,
                          fontWeight: FontWeight.w700,
                          color: skin.inkColor.withValues(alpha: 0.045),
                          height: 1,
                        ),
                      ),
                    ),
                    Center(
                      child: skin.isSticker
                          ? HandDrawnSticker(
                              glyph: glyph,
                              size: 56,
                              angle: (name.hashCode.isEven ? -0.05 : 0.05),
                            )
                          : Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: skin.surfaceColor.withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: skin.cardBorderColor, width: 0.8),
                                boxShadow: skin.pillShadows,
                              ),
                              child: Text(
                                initial,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: skin.inkColor,
                                  letterSpacing: -0.4,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (hasImage && !skin.isSticker)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 54,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          if (skin.isSticker)
            Positioned(
              top: 6,
              left: 0,
              right: 0,
              child: Center(
                child: WashiTapeStrip(
                  width: 58,
                  height: 14,
                  angle: name.hashCode.isEven ? -0.035 : 0.035,
                ),
              ),
            ),
        ],
      ),
    );

    if (borderRadius == null) return content;
    return ClipRRect(borderRadius: borderRadius!, child: content);
  }
}

class KitchenAvatar extends StatelessWidget {
  final String initial;
  final String? imageUrl;
  final double size;
  final bool warm;

  const KitchenAvatar({
    super.key,
    required this.initial,
    this.imageUrl,
    this.size = 44,
    this.warm = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.28);
    if (imageUrl != null && imageUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: radius,
        child: AppImage(
          source: imageUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          fallback: _fallback(context, radius),
        ),
      );
    }
    return _fallback(context, radius);
  }

  Widget _fallback(BuildContext context, BorderRadius radius) {
    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: warm ? (isDark ? skin.accentColor : skin.inkColor) : skin.surfaceSoftColor,
        borderRadius: radius,
        border: warm ? null : Border.all(color: skin.cardBorderColor, width: 0.8),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: warm ? Colors.white : skin.inkColor,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _DishVisualPreset {
  final Color lightTop;
  final Color lightBottom;
  final Color darkTop;
  final Color darkBottom;
  final Color accent;
  final String motif;
  final IconData icon;

  const _DishVisualPreset({
    required this.lightTop,
    required this.lightBottom,
    required this.darkTop,
    required this.darkBottom,
    required this.accent,
    required this.motif,
    required this.icon,
  });
}

_DishVisualPreset _resolveDishVisual(String? dishName, List<String> tags, String? categoryHint) {
  final text = [
    dishName ?? '',
    categoryHint ?? '',
    ...tags,
  ].join(' ').toLowerCase();

  bool hasAny(List<String> keys) => keys.any(text.contains);

  if (hasAny(['烘焙', '甜点', '甜品', '蛋糕', '巴斯克', '提拉米苏', '曲奇', '蛋挞', '泡芙', '司康', '布丁', '面包', '可颂', '肉桂', '奶冻', '雪媚娘', '冰淇淋', 'cake', 'baking', 'dessert', 'cookie', 'pastry'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFFFF1EC),
      lightBottom: Color(0xFFFADDD2),
      darkTop: Color(0xFF3A2825),
      darkBottom: Color(0xFF2B1D1B),
      accent: Color(0xFFC96858),
      motif: '🍰',
      icon: CupertinoIcons.sparkles,
    );
  }
  if (hasAny(['咖啡', '拿铁', '美式', '柠檬茶', '奶茶', '杨枝甘露', '莫吉托', '金汤力', '热红酒', '饮品', '特调', '气泡水', '酸梅汤', 'coffee', 'tea', 'drink', 'cocktail'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFF1F6F3),
      lightBottom: Color(0xFFDCECE3),
      darkTop: Color(0xFF202F2A),
      darkBottom: Color(0xFF182420),
      accent: Color(0xFF3E8466),
      motif: '🍹',
      icon: CupertinoIcons.drop_fill,
    );
  }
  if (hasAny(['海鲜', '水产', '鱼', '虾', '蟹', '扇贝', '生蚝', '蛤蜊', '花甲', '蛏', '三文鱼', '鳗鱼', 'seafood', 'fish', 'shrimp', 'salmon'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFEDF4FA),
      lightBottom: Color(0xFFD7E8F6),
      darkTop: Color(0xFF1F2D3A),
      darkBottom: Color(0xFF17222D),
      accent: Color(0xFF3A79A8),
      motif: '🦐',
      icon: CupertinoIcons.wind,
    );
  }
  if (hasAny(['川菜', '湘菜', '麻辣', '香辣', '酸辣', '干锅', '毛血旺', '水煮', '辣椒', '辣子', '口水鸡', 'spicy', 'sichuan', 'hunan'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFFFEFEA),
      lightBottom: Color(0xFFFBD8CC),
      darkTop: Color(0xFF3C231E),
      darkBottom: Color(0xFF2C1915),
      accent: Color(0xFFD24D2E),
      motif: '🌶️',
      icon: CupertinoIcons.flame_fill,
    );
  }
  if (hasAny(['靓汤', '汤羹', '暖锅', '火锅', '寿喜锅', '炖煲', '牛腩煲', '排骨汤', '鸡汤', '罗宋汤', '关东煮', 'soup', 'hotpot', 'stew'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFFCF4E6),
      lightBottom: Color(0xFFF3E2C4),
      darkTop: Color(0xFF352A1D),
      darkBottom: Color(0xFF281F15),
      accent: Color(0xFFB5762B),
      motif: '🍲',
      icon: CupertinoIcons.flame,
    );
  }
  if (hasAny(['西餐', '意面', '通心粉', '牛排', '披萨', '汉堡', '塔可', '羊排', '焗饭', 'pasta', 'steak', 'pizza', 'burger', 'western'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFFDF2E9),
      lightBottom: Color(0xFFF5DEC9),
      darkTop: Color(0xFF36271F),
      darkBottom: Color(0xFF291D17),
      accent: Color(0xFFC25E32),
      motif: '🍝',
      icon: CupertinoIcons.star_fill,
    );
  }
  if (hasAny(['日式', '韩式', '咖喱', '照烧', '肥牛', '拌饭', '年糕', '玉子烧', '唐扬', '章鱼', 'japanese', 'korean', 'curry'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFF3F5EC),
      lightBottom: Color(0xFFE3E8D3),
      darkTop: Color(0xFF262D20),
      darkBottom: Color(0xFF1C2217),
      accent: Color(0xFF647B3D),
      motif: '🍱',
      icon: CupertinoIcons.circle_grid_3x3_fill,
    );
  }
  if (hasAny(['早午餐', '轻食', '沙拉', '吐司', '贝果', '松饼', '三明治', '燕麦', '粥', '小笼包', '煎饼', 'brunch', 'salad', 'toast', 'breakfast'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFF2F7EE),
      lightBottom: Color(0xFFDFECD6),
      darkTop: Color(0xFF222E21),
      darkBottom: Color(0xFF192318),
      accent: Color(0xFF4F8A47),
      motif: '🥑',
      icon: CupertinoIcons.sun_max_fill,
    );
  }
  if (hasAny(['面条', '粉面', '主食', '炒饭', '拌面', '牛肉面', '水饺', '煎饺', '馄饨', '煲仔饭', '牛河', '螺蛳粉', 'noodle', 'rice', 'dumpling'])) {
    return const _DishVisualPreset(
      lightTop: Color(0xFFFBF3E4),
      lightBottom: Color(0xFFF1E0BF),
      darkTop: Color(0xFF342B1E),
      darkBottom: Color(0xFF272016),
      accent: Color(0xFFAD7428),
      motif: '🍜',
      icon: CupertinoIcons.tray_full,
    );
  }
  // Default warm home-cooked Chinese palette
  return const _DishVisualPreset(
    lightTop: Color(0xFFFDF3EA),
    lightBottom: Color(0xFFF5E2CF),
    darkTop: Color(0xFF34271F),
    darkBottom: Color(0xFF271D17),
    accent: Color(0xFFC46438),
    motif: '🥘',
    icon: CupertinoIcons.house_fill,
  );
}

class DishCover extends StatelessWidget {
  final String? imageUrl;
  final String initial;
  final double size;
  final double? width;
  final double? height;
  final double radius;
  final String? dishName;
  final List<String> tags;
  final String? categoryHint;

  const DishCover({
    super.key,
    this.imageUrl,
    required this.initial,
    this.size = 78,
    this.width,
    this.height,
    this.radius = 12,
    this.dishName,
    this.tags = const [],
    this.categoryHint,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final w = width ?? size;
    final h = height ?? size;
    final minDim = w < h ? w : h;
    final preset = _resolveDishVisual(dishName, tags, categoryHint);
    final isDark = skin.isDark;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AppImage(
        source: imageUrl,
        width: w,
        height: h,
        fit: BoxFit.cover,
        fallback: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [preset.darkTop, preset.darkBottom]
                  : [preset.lightTop, preset.lightBottom],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: preset.accent.withValues(alpha: isDark ? 0.25 : 0.16),
              width: 0.7,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Subtle plate ring illustration accent
              Container(
                width: minDim * 0.68,
                height: minDim * 0.68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isDark ? Colors.white : Colors.white).withValues(alpha: isDark ? 0.06 : 0.52),
                  border: Border.all(
                    color: preset.accent.withValues(alpha: isDark ? 0.28 : 0.22),
                    width: 1,
                  ),
                ),
              ),
              Text(
                preset.motif,
                style: TextStyle(fontSize: (minDim * 0.38).clamp(18.0, 42.0)),
              ),
              if (minDim >= 68 && initial.isNotEmpty)
                Positioned(
                  right: 6,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.black : Colors.white).withValues(alpha: isDark ? 0.35 : 0.78),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      initial,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: preset.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class InlineCartStepper extends StatelessWidget {
  final int count;
  final bool soldOut;
  final String soldOutLabel;
  final bool soldOutDanger;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final VoidCallback? onSoldOutTap;

  const InlineCartStepper({
    super.key,
    required this.count,
    required this.soldOut,
    this.soldOutLabel = '缺料',
    this.soldOutDanger = false,
    required this.onAdd,
    required this.onRemove,
    this.onSoldOutTap,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final addBg = isDark ? skin.accentColor : skin.inkColor;

    if (soldOut) {
      return TactilePress(
        onTap: onSoldOutTap,
        semanticLabel: soldOutLabel,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: soldOutDanger ? AppColors.dangerBg : skin.surfaceSoftColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            soldOutLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: soldOutDanger ? AppColors.danger : skin.mutedInkColor,
            ),
          ),
        ),
      );
    }

    if (count <= 0) {
      return TactilePress(
        onTap: () {
          HapticFeedback.lightImpact();
          onAdd();
        },
        haptic: false,
        semanticLabel: '加入点单',
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: addBg,
                shape: BoxShape.circle,
              ),
              child: const Icon(CupertinoIcons.plus, color: Colors.white, size: 15),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TactilePress(
          onTap: () {
            HapticFeedback.lightImpact();
            onRemove();
          },
          haptic: false,
          semanticLabel: '减少一份',
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: skin.surfaceColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: skin.cardBorderColor, width: 1),
                ),
                child: Icon(CupertinoIcons.minus, color: skin.inkColor, size: 13),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: skin.inkColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        TactilePress(
          onTap: () {
            HapticFeedback.lightImpact();
            onAdd();
          },
          haptic: false,
          semanticLabel: '增加一份',
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: addBg,
                  shape: BoxShape.circle,
                ),
                child: const Icon(CupertinoIcons.plus, color: Colors.white, size: 13),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PrimaryPillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  const PrimaryPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || loading;
    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color bg;
    final Color fg;
    if (skin.isSticker) {
      bg = isDark ? skin.accentColor : skin.inkColor;
      fg = Colors.white;
    } else {
      // Swiss minimalist high-contrast button: obsidian ink in light mode, warm alabaster in dark mode
      bg = isDark ? skin.inkColor : skin.inkColor;
      fg = isDark ? const Color(0xFF141413) : Colors.white;
    }
    return TactilePress(
      onTap: disabled
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onPressed!();
            },
      haptic: false,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: disabled ? 0.45 : 1,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: skin.isSticker
                ? Border.all(color: skin.cardBorderColor, width: 1.6)
                : null,
            boxShadow: skin.buttonShadows,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (loading) ...[
                CupertinoActivityIndicator(color: fg, radius: 8.5),
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(icon, color: fg, size: 17),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class GhostPillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool danger;
  final IconData? icon;

  const GhostPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.danger = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final color = danger ? AppColors.danger : skin.inkColor;
    final border = danger ? AppColors.dangerBorder : skin.cardBorderColor;
    return TactilePress(
      onTap: onPressed,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: onPressed == null ? 0.45 : 1.0,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 13.5, horizontal: 20),
          decoration: BoxDecoration(
            color: skin.surfaceColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: danger && skin.isSticker ? AppColors.danger : border,
              width: skin.isSticker ? 1.6 : 0.9,
            ),
            boxShadow: skin.isSticker ? skin.pillShadows : const <BoxShadow>[],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: color, size: 16),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: color,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final Color? bg;
  final Color? iconColor;
  final String? semanticLabel;

  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.bg,
    this.iconColor,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TactilePress(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg ?? (active ? skin.inkColor : skin.surfaceColor),
              shape: BoxShape.circle,
              border: active || bg != null
                  ? (skin.isSticker ? Border.all(color: skin.pillBorderColor, width: 1.4) : null)
                  : Border.all(color: skin.pillBorderColor, width: skin.isSticker ? 1.5 : 0.8),
              boxShadow: skin.pillShadows,
            ),
            child: Icon(
              icon,
              size: 17,
              color: iconColor ?? (active ? (isDark ? const Color(0xFF141413) : Colors.white) : skin.inkColor),
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 52, horizontal: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: skin.surfaceSoftColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: skin.cardBorderColor, width: 0.8),
            ),
            child: Icon(icon, color: skin.secondaryInkColor, size: 24),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: skin.inkColor,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: skin.secondaryInkColor,
                height: 1.5,
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 20),
            action!,
          ],
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  final String message;
  final bool isError;
  final VoidCallback? onTap;
  final String? actionLabel;

  const InfoBanner({
    super.key,
    required this.message,
    this.isError = true,
    this.onTap,
    this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final errorBg = isDark ? const Color(0xFF2D1B1C) : AppColors.dangerBg;
    final errorBorder = isDark ? const Color(0xFF5C2B2E) : AppColors.dangerBorder;
    final errorFg = isDark ? const Color(0xFFF68B8F) : AppColors.danger;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isError ? errorBg : skin.surfaceSoftColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isError ? errorBorder : skin.cardBorderColor,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isError ? CupertinoIcons.exclamationmark_circle : CupertinoIcons.info,
              size: 16,
              color: isError ? errorFg : skin.secondaryInkColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  color: isError ? errorFg : skin.inkColor,
                  height: 1.45,
                ),
              ),
            ),
            if (onTap != null && actionLabel != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isError ? errorFg.withValues(alpha: 0.14) : skin.surfaceColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isError ? errorFg : skin.inkColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class SmallTag extends StatelessWidget {
  final String label;
  final Color? bg;
  final Color? fg;
  final IconData? icon;

  const SmallTag({super.key, required this.label, this.bg, this.fg, this.icon});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final resolvedFg = fg ?? skin.secondaryInkColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? skin.surfaceSoftColor,
        borderRadius: BorderRadius.circular(skin.isSticker ? 8 : 6),
        border: skin.isSticker
            ? Border.all(color: skin.pillBorderColor.withValues(alpha: 0.45), width: 1.0)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: resolvedFg),
            const SizedBox(width: 3.5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: skin.isSticker ? FontWeight.w600 : FontWeight.w500,
              color: resolvedFg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reduced-motion aware skeleton block for loading states (avoids centered spinner slop).
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: skin.surfaceSoftColor,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Skeleton placeholder matching KitchenCard proportions so loading has zero layout shift.
class KitchenCardSkeleton extends StatelessWidget {
  final int count;

  const KitchenCardSkeleton({super.key, this.count = 2});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      children: List.generate(count, (i) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: AppCard(
            padding: EdgeInsets.zero,
            radius: skin.cardRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: double.infinity, height: 156, radius: 0),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: const [
                          SkeletonBox(width: 148, height: 18, radius: 6),
                          Spacer(),
                          SkeletonBox(width: 62, height: 22, radius: 999),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const SkeletonBox(width: 220, height: 13, radius: 5),
                      const SizedBox(height: 12),
                      Row(
                        children: const [
                          SkeletonBox(width: 72, height: 22, radius: 999),
                          SizedBox(width: 6),
                          SkeletonBox(width: 84, height: 22, radius: 999),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Skeleton placeholder matching OrderCard proportions for OrdersScreen.
class OrderCardSkeleton extends StatelessWidget {
  final int count;

  const OrderCardSkeleton({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(count, (i) {
        return const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: EdgeInsets.all(16),
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkeletonBox(width: 124, height: 16, radius: 6),
                    Spacer(),
                    SkeletonBox(width: 64, height: 22, radius: 999),
                  ],
                ),
                SizedBox(height: 10),
                SkeletonBox(width: double.infinity, height: 13, radius: 5),
                SizedBox(height: 8),
                SkeletonBox(width: 160, height: 12, radius: 5),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Minimal iOS system-red dot indicating an unseen new/updated dish or category.
class RedDotBadge extends StatelessWidget {
  final double size;

  const RedDotBadge({super.key, this.size = 7});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: AppColors.danger,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Monochrome 1-5 star bar (interactive when [onChanged] is provided).
class StarRatingBar extends StatelessWidget {
  final int score;
  final double size;
  final ValueChanged<int>? onChanged;

  const StarRatingBar({
    super.key,
    required this.score,
    this.size = 16,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final value = i + 1;
        final filled = value <= score;
        final icon = Icon(
          filled ? CupertinoIcons.star_fill : CupertinoIcons.star,
          size: size,
          color: filled ? AppColors.textPrimary : AppColors.primaryBorder,
        );
        if (onChanged == null) {
          return Padding(
            padding: EdgeInsets.only(right: i < 4 ? 2 : 0),
            child: icon,
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onChanged!(value);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: icon,
          ),
        );
      }),
    );
  }
}

/// Native iOS bottom sheet for rating a dish (1-5 stars + optional short comment).
Future<DishRating?> showDishRatingSheet(
  BuildContext context, {
  required int kitchenId,
  required int dishId,
  required String dishName,
  int? orderId,
  DishRating? existing,
}) async {
  int score = existing?.score ?? 5;
  final commentCtrl = TextEditingController(text: existing?.comment ?? '');
  bool saving = false;
  String? err;

  return showModalBottomSheet<DishRating>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.skin.surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 26,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '给「$dishName」打分',
                  style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                if (err != null) InfoBanner(message: err!),
                Center(
                  child: Column(
                    children: [
                      StarRatingBar(
                        score: score,
                        size: 32,
                        onChanged: (v) => setSheetState(() => score = v),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$score 星',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: commentCtrl,
                  maxLines: 2,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: '评价（选填）',
                    hintText: '写一句口味反馈',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 18),
                PrimaryPillButton(
                  label: existing != null ? '更新评分' : '提交评分',
                  loading: saving,
                  onPressed: () async {
                    setSheetState(() {
                      saving = true;
                      err = null;
                    });
                    try {
                      final state = AppStateScope.read(context);
                      final rater = state.dinerName.isNotEmpty
                          ? state.dinerName
                          : (state.currentUser?.displayName ?? '朋友');
                      final saved = await state.backend.submitDishRating(
                        kitchenId: kitchenId,
                        dishId: dishId,
                        orderId: orderId,
                        score: score,
                        comment: commentCtrl.text.trim(),
                        raterName: rater,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, saved);
                    } catch (e) {
                      setSheetState(() {
                        saving = false;
                        err = friendlyError(e);
                      });
                    }
                  },
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// Retro-bistro operating status pill: 今日营业 / 仅接受预约 / 暂时打烊.
class OpenStatusBadge extends StatelessWidget {
  final String status; // open | reservation | closed
  final bool onDark;

  const OpenStatusBadge({super.key, required this.status, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final String label;
    final Color dotColor;
    final Color bg;
    final Color fg;

    switch (status) {
      case 'reservation':
        label = '仅接受预约';
        dotColor = skin.accentColor;
        bg = onDark ? skin.surfaceColor.withValues(alpha: 0.96) : skin.surfaceSoftColor;
        fg = skin.inkColor;
      case 'closed':
        label = '暂时打烊';
        dotColor = skin.mutedInkColor;
        bg = onDark ? skin.surfaceColor.withValues(alpha: 0.94) : skin.surfaceSoftColor;
        fg = skin.secondaryInkColor;
      default:
        label = '今日营业';
        dotColor = AppColors.olive;
        bg = onDark ? skin.surfaceColor.withValues(alpha: 0.96) : skin.surfaceSoftColor;
        fg = skin.inkColor;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: skin.isSticker ? skin.pillBorderColor : skin.cardBorderColor,
          width: skin.isSticker ? 1.4 : 0.7,
        ),
        boxShadow: skin.isSticker
            ? [
                BoxShadow(
                  color: skin.pillShadows.first.color,
                  offset: const Offset(1.5, 1.5),
                  blurRadius: 0,
                ),
              ]
            : skin.pillShadows,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }
}

/// Signature dish / chef's recommendation pill.
class SignatureBadge extends StatelessWidget {
  final String label;

  const SignatureBadge({super.key, this.label = '主厨招牌'});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: skin.accentSoftColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: skin.accentColor.withValues(alpha: 0.28),
          width: 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(CupertinoIcons.star_fill, size: 10.5, color: skin.accentColor),
          const SizedBox(width: 3.5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: skin.accentColor,
            ),
          ),
        ],
      ),
    );
  }
}
