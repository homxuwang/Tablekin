import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Design tokens for Tablekin 2.0: Bright & Minimal iOS aesthetic.
/// Sunlit alabaster canvas, pure white elevated cards, crisp charcoal ink,
/// and vivid appetizing coral-tangerine & fresh herb green accents.
class AppColors {
  // Primary crisp charcoal ink (90% neutral system)
  static const Color primary = Color(0xFF181A1F);
  static const Color primaryLight = Color(0xFFF2F3F6);
  static const Color primaryBorder = Color(0xFFE6E8EE);
  static const Color primaryDark = Color(0xFF101216);

  // Single restrained warm coral accent (used sparingly for high-signal dots & CTAs)
  static const Color accent = Color(0xFFE56B44);
  static const Color accentSoft = Color(0xFFFDF3EE);
  static const Color accentBorder = Color(0xFFF6D9CC);

  // Soft muted sage (kept subtle for non-home status indicators)
  static const Color olive = Color(0xFF3E8E63);
  static const Color oliveSoft = Color(0xFFEEF6F1);
  static const Color oliveBorder = Color(0xFFD2E7DA);

  // Soft warm sand (muted so it never clashes with primary coral)
  static const Color amber = Color(0xFFC9822B);
  static const Color amberSoft = Color(0xFFFBF4EA);
  static const Color amberBorder = Color(0xFFF2DFC4);

  // Bright, pure neutral light surfaces
  static const Color background = Color(0xFFF8F9FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSoft = Color(0xFFF2F3F6);
  static const Color border = Color(0xFFECEEF2);

  // Crisp modern iOS dark mode surfaces
  static const Color darkBackground = Color(0xFF111318);
  static const Color darkSurface = Color(0xFF1B1F27);
  static const Color darkSurfaceSoft = Color(0xFF252A34);
  static const Color darkBorder = Color(0xFF313744);

  // Typography hierarchy
  static const Color textPrimary = Color(0xFF181A1F);
  static const Color textSecondary = Color(0xFF646A73);
  static const Color textMuted = Color(0xFF9AA1AC);

  // Semantic order status tokens
  static const Color waitBg = amberSoft;
  static const Color waitText = amber;

  static const Color ackBg = primaryLight;
  static const Color ackText = primary;

  static const Color doingBg = accentSoft;
  static const Color doingText = accent;

  static const Color doneBg = oliveSoft;
  static const Color doneText = olive;

  // Crisp crimson destructive token
  static const Color danger = Color(0xFFE5484D);
  static const Color dangerBg = Color(0xFFFFEFEF);
  static const Color dangerBorder = Color(0xFFFAC7C9);

  static const Color mutedBg = Color(0xFFEDF0F4);
}

/// Available global UI skins for Tablekin.
enum AppSkinId {
  brightMinimal('bright_minimal'),
  handDrawnSticker('hand_drawn_sticker');

  final String storageKey;
  const AppSkinId(this.storageKey);

  static AppSkinId fromStorageKey(String? raw) {
    for (final id in AppSkinId.values) {
      if (id.storageKey == raw) return id;
    }
    return AppSkinId.brightMinimal;
  }
}

/// Display metadata & preview palette for each global UI skin.
class AppSkinPreset {
  final AppSkinId id;
  final String name;
  final String subtitle;
  final String badge;
  final Color previewCanvas;
  final Color previewCard;
  final Color previewInk;
  final Color previewAccent;
  final Color previewTape;
  final String? previewStickerAsset;

  const AppSkinPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.badge,
    required this.previewCanvas,
    required this.previewCard,
    required this.previewInk,
    required this.previewAccent,
    required this.previewTape,
    this.previewStickerAsset,
  });

  static const AppSkinPreset brightMinimal = AppSkinPreset(
    id: AppSkinId.brightMinimal,
    name: '极简明朗',
    subtitle: '纯白留白 · 细腻微影 · 轻盈呼吸感',
    badge: '默认',
    previewCanvas: Color(0xFFF8F9FA),
    previewCard: Color(0xFFFFFFFF),
    previewInk: Color(0xFF181A1F),
    previewAccent: Color(0xFFE56B44),
    previewTape: Color(0xFFECEEF2),
  );

  static const AppSkinPreset handDrawnSticker = AppSkinPreset(
    id: AppSkinId.handDrawnSticker,
    name: '手绘贴纸',
    subtitle: '奶油点阵纸 · 墨线描边 · 胶带与贴纸',
    badge: '手绘',
    previewCanvas: Color(0xFFFAF6ED),
    previewCard: Color(0xFFFFFDF8),
    previewInk: Color(0xFF26211D),
    previewAccent: Color(0xFFE56B44),
    previewTape: Color(0xFFEFE0C6),
    previewStickerAsset: 'assets/stickers/sticker_pot.png',
  );

  static const List<AppSkinPreset> all = [
    brightMinimal,
    handDrawnSticker,
  ];

  static AppSkinPreset byId(AppSkinId id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return brightMinimal;
  }
}

/// Pluggable UI skin tokens (ThemeExtension) enabling instant switching between
/// skins like "Bright Minimal" and "Hand-Drawn Sticker" without duplicating screens.
class AppSkinData extends ThemeExtension<AppSkinData> {
  final AppSkinId skinId;
  final Color canvasColor;
  final Color dotGridColor;
  final Color surfaceColor;
  final Color surfaceSoftColor;
  final Color inkColor;
  final Color secondaryInkColor;
  final Color mutedInkColor;
  final Color accentColor;
  final Color accentSoftColor;
  final Color tapeColor;
  final double cardRadius;
  final double cardBorderWidth;
  final Color cardBorderColor;
  final List<BoxShadow> cardShadows;
  final double pillBorderWidth;
  final Color pillBorderColor;
  final List<BoxShadow> pillShadows;
  final List<BoxShadow> buttonShadows;
  final Color navBarColor;
  final Color navBarBorderColor;
  final double navBarBorderWidth;

  const AppSkinData({
    required this.skinId,
    required this.canvasColor,
    required this.dotGridColor,
    required this.surfaceColor,
    required this.surfaceSoftColor,
    required this.inkColor,
    required this.secondaryInkColor,
    required this.mutedInkColor,
    required this.accentColor,
    required this.accentSoftColor,
    required this.tapeColor,
    required this.cardRadius,
    required this.cardBorderWidth,
    required this.cardBorderColor,
    required this.cardShadows,
    required this.pillBorderWidth,
    required this.pillBorderColor,
    required this.pillShadows,
    required this.buttonShadows,
    required this.navBarColor,
    required this.navBarBorderColor,
    required this.navBarBorderWidth,
  });

  bool get isSticker => skinId == AppSkinId.handDrawnSticker;

  static const AppSkinData brightMinimalLight = AppSkinData(
    skinId: AppSkinId.brightMinimal,
    canvasColor: AppColors.background,
    dotGridColor: Colors.transparent,
    surfaceColor: AppColors.surface,
    surfaceSoftColor: AppColors.surfaceSoft,
    inkColor: AppColors.textPrimary,
    secondaryInkColor: AppColors.textSecondary,
    mutedInkColor: AppColors.textMuted,
    accentColor: AppColors.accent,
    accentSoftColor: AppColors.accentSoft,
    tapeColor: Colors.transparent,
    cardRadius: 20,
    cardBorderWidth: 0.75,
    cardBorderColor: AppColors.border,
    cardShadows: [
      BoxShadow(
        color: Color(0x0A101828),
        blurRadius: 16,
        offset: Offset(0, 4),
      ),
    ],
    pillBorderWidth: 0.75,
    pillBorderColor: AppColors.border,
    pillShadows: [
      BoxShadow(
        color: Color(0x07101828),
        blurRadius: 10,
        offset: Offset(0, 2),
      ),
    ],
    buttonShadows: [],
    navBarColor: Color(0xEBFFFFFF),
    navBarBorderColor: AppColors.border,
    navBarBorderWidth: 0.7,
  );

  static const AppSkinData brightMinimalDark = AppSkinData(
    skinId: AppSkinId.brightMinimal,
    canvasColor: AppColors.darkBackground,
    dotGridColor: Colors.transparent,
    surfaceColor: AppColors.darkSurface,
    surfaceSoftColor: AppColors.darkSurfaceSoft,
    inkColor: Color(0xFFF4F6F9),
    secondaryInkColor: Color(0xFFA8B0BC),
    mutedInkColor: Color(0xFF7B8390),
    accentColor: Color(0xFFE57853),
    accentSoftColor: Color(0xFF33231D),
    tapeColor: Colors.transparent,
    cardRadius: 20,
    cardBorderWidth: 0.75,
    cardBorderColor: AppColors.darkBorder,
    cardShadows: [],
    pillBorderWidth: 0.75,
    pillBorderColor: AppColors.darkBorder,
    pillShadows: [],
    buttonShadows: [],
    navBarColor: Color(0xEB1B1F27),
    navBarBorderColor: AppColors.darkBorder,
    navBarBorderWidth: 0.7,
  );

  static const AppSkinData handDrawnStickerLight = AppSkinData(
    skinId: AppSkinId.handDrawnSticker,
    canvasColor: Color(0xFFFAF6ED),
    dotGridColor: Color(0xFFDAD0BE),
    surfaceColor: Color(0xFFFFFDF8),
    surfaceSoftColor: Color(0xFFF3ECE0),
    inkColor: Color(0xFF26211D),
    secondaryInkColor: Color(0xFF6B6258),
    mutedInkColor: Color(0xFF9A9083),
    accentColor: Color(0xFFE56B44),
    accentSoftColor: Color(0xFFFDECE4),
    tapeColor: Color(0xDDEFE0C4),
    cardRadius: 18,
    cardBorderWidth: 1.8,
    cardBorderColor: Color(0xFF26211D),
    cardShadows: [
      BoxShadow(
        color: Color(0xFF26211D),
        blurRadius: 0,
        offset: Offset(3, 3),
      ),
    ],
    pillBorderWidth: 1.5,
    pillBorderColor: Color(0xFF26211D),
    pillShadows: [
      BoxShadow(
        color: Color(0xFF26211D),
        blurRadius: 0,
        offset: Offset(2, 2),
      ),
    ],
    buttonShadows: [
      BoxShadow(
        color: Color(0xFF26211D),
        blurRadius: 0,
        offset: Offset(2.5, 2.5),
      ),
    ],
    navBarColor: Color(0xFFFFFDF8),
    navBarBorderColor: Color(0xFF26211D),
    navBarBorderWidth: 1.8,
  );

  static const AppSkinData handDrawnStickerDark = AppSkinData(
    skinId: AppSkinId.handDrawnSticker,
    canvasColor: Color(0xFF1C1A17),
    dotGridColor: Color(0xFF342F29),
    surfaceColor: Color(0xFF26231F),
    surfaceSoftColor: Color(0xFF322D27),
    inkColor: Color(0xFFF5EFE6),
    secondaryInkColor: Color(0xFFB5AA9C),
    mutedInkColor: Color(0xFF847A6E),
    accentColor: Color(0xFFE87B56),
    accentSoftColor: Color(0xFF3A2922),
    tapeColor: Color(0xCC4B4135),
    cardRadius: 18,
    cardBorderWidth: 1.7,
    cardBorderColor: Color(0xFF696054),
    cardShadows: [
      BoxShadow(
        color: Color(0xFF0D0B0A),
        blurRadius: 0,
        offset: Offset(3, 3),
      ),
    ],
    pillBorderWidth: 1.4,
    pillBorderColor: Color(0xFF696054),
    pillShadows: [
      BoxShadow(
        color: Color(0xFF0D0B0A),
        blurRadius: 0,
        offset: Offset(2, 2),
      ),
    ],
    buttonShadows: [
      BoxShadow(
        color: Color(0xFF0D0B0A),
        blurRadius: 0,
        offset: Offset(2.5, 2.5),
      ),
    ],
    navBarColor: Color(0xFF26231F),
    navBarBorderColor: Color(0xFF696054),
    navBarBorderWidth: 1.7,
  );

  static AppSkinData resolve(AppSkinId skin, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (skin) {
      AppSkinId.brightMinimal => dark ? brightMinimalDark : brightMinimalLight,
      AppSkinId.handDrawnSticker => dark ? handDrawnStickerDark : handDrawnStickerLight,
    };
  }

  @override
  AppSkinData copyWith({
    AppSkinId? skinId,
    Color? canvasColor,
    Color? dotGridColor,
    Color? surfaceColor,
    Color? surfaceSoftColor,
    Color? inkColor,
    Color? secondaryInkColor,
    Color? mutedInkColor,
    Color? accentColor,
    Color? accentSoftColor,
    Color? tapeColor,
    double? cardRadius,
    double? cardBorderWidth,
    Color? cardBorderColor,
    List<BoxShadow>? cardShadows,
    double? pillBorderWidth,
    Color? pillBorderColor,
    List<BoxShadow>? pillShadows,
    List<BoxShadow>? buttonShadows,
    Color? navBarColor,
    Color? navBarBorderColor,
    double? navBarBorderWidth,
  }) {
    return AppSkinData(
      skinId: skinId ?? this.skinId,
      canvasColor: canvasColor ?? this.canvasColor,
      dotGridColor: dotGridColor ?? this.dotGridColor,
      surfaceColor: surfaceColor ?? this.surfaceColor,
      surfaceSoftColor: surfaceSoftColor ?? this.surfaceSoftColor,
      inkColor: inkColor ?? this.inkColor,
      secondaryInkColor: secondaryInkColor ?? this.secondaryInkColor,
      mutedInkColor: mutedInkColor ?? this.mutedInkColor,
      accentColor: accentColor ?? this.accentColor,
      accentSoftColor: accentSoftColor ?? this.accentSoftColor,
      tapeColor: tapeColor ?? this.tapeColor,
      cardRadius: cardRadius ?? this.cardRadius,
      cardBorderWidth: cardBorderWidth ?? this.cardBorderWidth,
      cardBorderColor: cardBorderColor ?? this.cardBorderColor,
      cardShadows: cardShadows ?? this.cardShadows,
      pillBorderWidth: pillBorderWidth ?? this.pillBorderWidth,
      pillBorderColor: pillBorderColor ?? this.pillBorderColor,
      pillShadows: pillShadows ?? this.pillShadows,
      buttonShadows: buttonShadows ?? this.buttonShadows,
      navBarColor: navBarColor ?? this.navBarColor,
      navBarBorderColor: navBarBorderColor ?? this.navBarBorderColor,
      navBarBorderWidth: navBarBorderWidth ?? this.navBarBorderWidth,
    );
  }

  @override
  AppSkinData lerp(ThemeExtension<AppSkinData>? other, double t) {
    if (other is! AppSkinData) return this;
    return AppSkinData(
      skinId: t < 0.5 ? skinId : other.skinId,
      canvasColor: Color.lerp(canvasColor, other.canvasColor, t) ?? canvasColor,
      dotGridColor: Color.lerp(dotGridColor, other.dotGridColor, t) ?? dotGridColor,
      surfaceColor: Color.lerp(surfaceColor, other.surfaceColor, t) ?? surfaceColor,
      surfaceSoftColor: Color.lerp(surfaceSoftColor, other.surfaceSoftColor, t) ?? surfaceSoftColor,
      inkColor: Color.lerp(inkColor, other.inkColor, t) ?? inkColor,
      secondaryInkColor: Color.lerp(secondaryInkColor, other.secondaryInkColor, t) ?? secondaryInkColor,
      mutedInkColor: Color.lerp(mutedInkColor, other.mutedInkColor, t) ?? mutedInkColor,
      accentColor: Color.lerp(accentColor, other.accentColor, t) ?? accentColor,
      accentSoftColor: Color.lerp(accentSoftColor, other.accentSoftColor, t) ?? accentSoftColor,
      tapeColor: Color.lerp(tapeColor, other.tapeColor, t) ?? tapeColor,
      cardRadius: _lerpDouble(cardRadius, other.cardRadius, t),
      cardBorderWidth: _lerpDouble(cardBorderWidth, other.cardBorderWidth, t),
      cardBorderColor: Color.lerp(cardBorderColor, other.cardBorderColor, t) ?? cardBorderColor,
      cardShadows: t < 0.5 ? cardShadows : other.cardShadows,
      pillBorderWidth: _lerpDouble(pillBorderWidth, other.pillBorderWidth, t),
      pillBorderColor: Color.lerp(pillBorderColor, other.pillBorderColor, t) ?? pillBorderColor,
      pillShadows: t < 0.5 ? pillShadows : other.pillShadows,
      buttonShadows: t < 0.5 ? buttonShadows : other.buttonShadows,
      navBarColor: Color.lerp(navBarColor, other.navBarColor, t) ?? navBarColor,
      navBarBorderColor: Color.lerp(navBarBorderColor, other.navBarBorderColor, t) ?? navBarBorderColor,
      navBarBorderWidth: _lerpDouble(navBarBorderWidth, other.navBarBorderWidth, t),
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

extension AppSkinContext on BuildContext {
  AppSkinData get skin {
    final ext = Theme.of(this).extension<AppSkinData>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? AppSkinData.brightMinimalDark
        : AppSkinData.brightMinimalLight;
  }
}

class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
}

class AppRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double pill = 999;
}

/// Curated kitchen atmosphere presets (Phase 8 data-driven Theme Engine).
class KitchenThemePreset {
  final String id;
  final String name;
  final String subtitle;
  final bool isPlus;
  final Color paper;
  final Color headerBg;
  final Color ink;
  final Color accent;
  final Color badgeBg;
  final double cardRadius;

  const KitchenThemePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    this.isPlus = false,
    required this.paper,
    required this.headerBg,
    required this.ink,
    required this.accent,
    required this.badgeBg,
    this.cardRadius = 16,
  });

  static const KitchenThemePreset retroBistro = KitchenThemePreset(
    id: 'retro_bistro',
    name: '复古小馆',
    subtitle: '奶油纸张 · 暖棕 · 橄榄绿',
    isPlus: false,
    paper: Color(0xFFFFFDF8),
    headerBg: Color(0xFF3B2A1E),
    ink: Color(0xFF2A1F18),
    accent: Color(0xFFB85C32),
    badgeBg: Color(0xFFE8EFE4),
  );

  static const KitchenThemePreset warmWood = KitchenThemePreset(
    id: 'warm_wood',
    name: '日式暖木食堂',
    subtitle: '胡桃木色 · 亚麻 · 焦糖暖调',
    isPlus: false,
    paper: Color(0xFFFCF8F2),
    headerBg: Color(0xFF4A3322),
    ink: Color(0xFF2E2016),
    accent: Color(0xFFA6632E),
    badgeBg: Color(0xFFF4E8D8),
  );

  static const KitchenThemePreset oliveGarden = KitchenThemePreset(
    id: 'olive_garden',
    name: '橄榄花园',
    subtitle: '鼠尾草绿 · 象牙白 · 温柔草木',
    isPlus: false,
    paper: Color(0xFFFAFBF6),
    headerBg: Color(0xFF2F402C),
    ink: Color(0xFF232E21),
    accent: Color(0xFF4E6444),
    badgeBg: Color(0xFFE6EFE2),
  );

  static const KitchenThemePreset healingJournal = KitchenThemePreset(
    id: 'healing_journal',
    name: '治愈手帐风',
    subtitle: '奶杏手帐纸 · 樱花粉棕 · 温柔日常',
    isPlus: true,
    paper: Color(0xFFFFF9F5),
    headerBg: Color(0xFF6B4944),
    ink: Color(0xFF3A2825),
    accent: Color(0xFFC96F63),
    badgeBg: Color(0xFFFAEAE6),
    cardRadius: 20,
  );

  static const KitchenThemePreset midnightIzakaya = KitchenThemePreset(
    id: 'midnight_izakaya',
    name: '深夜酒馆',
    subtitle: '靛青夜色 · 琥珀灯火 · 微醺暖木',
    isPlus: true,
    paper: Color(0xFFF7F5F0),
    headerBg: Color(0xFF233142),
    ink: Color(0xFF1E2733),
    accent: Color(0xFFC47D3B),
    badgeBg: Color(0xFFEAECEF),
    cardRadius: 14,
  );

  static const KitchenThemePreset frenchPatisserie = KitchenThemePreset(
    id: 'french_patisserie',
    name: '法式烘焙沙龙',
    subtitle: '香槟奶油 · 复古玫瑰金 · 柔和灰绿',
    isPlus: true,
    paper: Color(0xFFFEFBF6),
    headerBg: Color(0xFF5C4B51),
    ink: Color(0xFF33282C),
    accent: Color(0xFFB57B6E),
    badgeBg: Color(0xFFF3ECE8),
    cardRadius: 18,
  );

  static const List<KitchenThemePreset> all = [
    retroBistro,
    warmWood,
    oliveGarden,
    healingJournal,
    midnightIzakaya,
    frenchPatisserie,
  ];

  static List<KitchenThemePreset> get freePresets =>
      all.where((p) => !p.isPlus).toList(growable: false);

  static KitchenThemePreset byId(String id) {
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return retroBistro;
  }
}

class AppTheme {
  static ThemeData get light =>
      build(skin: AppSkinId.brightMinimal, brightness: Brightness.light);

  static ThemeData get dark =>
      build(skin: AppSkinId.brightMinimal, brightness: Brightness.dark);

  static ThemeData build({
    required AppSkinId skin,
    required Brightness brightness,
  }) {
    final s = AppSkinData.resolve(skin, brightness);
    final isDark = brightness == Brightness.dark;
    final primaryColor = isDark ? s.accentColor : s.inkColor;
    final onPrimaryColor = isDark ? const Color(0xFF1A1410) : const Color(0xFFFFFDF8);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: s.canvasColor,
      primaryColor: primaryColor,
      colorScheme: isDark
          ? ColorScheme.dark(
              primary: primaryColor,
              onPrimary: onPrimaryColor,
              secondary: const Color(0xFF88A47B),
              onSecondary: const Color(0xFF181411),
              tertiary: s.accentColor,
              surface: s.surfaceColor,
              onSurface: s.inkColor,
              error: const Color(0xFFE2665A),
            )
          : ColorScheme.light(
              primary: primaryColor,
              onPrimary: onPrimaryColor,
              secondary: AppColors.olive,
              onSecondary: const Color(0xFFFFFDF8),
              tertiary: s.accentColor,
              surface: s.surfaceColor,
              onSurface: s.inkColor,
              error: AppColors.danger,
            ),
      fontFamily: '.SF Pro Text',
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: primaryColor,
        scaffoldBackgroundColor: s.canvasColor,
        barBackgroundColor: s.navBarColor,
      ),
      extensions: [s],
      appBarTheme: AppBarTheme(
        backgroundColor: s.canvasColor,
        foregroundColor: s.inkColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: s.inkColor,
          fontSize: 16.5,
          fontWeight: s.isSticker ? FontWeight.w700 : FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: s.surfaceColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(s.cardRadius),
          side: BorderSide(color: s.cardBorderColor, width: s.cardBorderWidth),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s.isSticker ? s.surfaceColor : s.surfaceSoftColor,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(s.isSticker ? 14 : 12),
          borderSide: BorderSide(
            color: s.pillBorderColor,
            width: s.isSticker ? 1.5 : 0,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(s.isSticker ? 14 : 12),
          borderSide: BorderSide(
            color: s.pillBorderColor,
            width: s.isSticker ? 1.5 : 0.6,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(s.isSticker ? 14 : 12),
          borderSide: BorderSide(color: primaryColor, width: s.isSticker ? 2.0 : 1.2),
        ),
        labelStyle: TextStyle(color: s.secondaryInkColor, fontSize: 14),
        hintStyle: TextStyle(color: s.mutedInkColor, fontSize: 14),
      ),
      dividerTheme: DividerThemeData(
        color: s.isSticker ? s.cardBorderColor.withValues(alpha: 0.16) : s.cardBorderColor,
        thickness: s.isSticker ? 1.0 : 0.7,
        space: 0.7,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? s.surfaceSoftColor : s.inkColor,
        contentTextStyle: TextStyle(
          color: isDark ? s.inkColor : const Color(0xFFFFFDF8),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: s.isSticker
              ? BorderSide(color: s.cardBorderColor, width: 1.4)
              : BorderSide.none,
        ),
      ),
    );
  }
}
