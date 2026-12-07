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

/// Pluggable UI skin tokens (ThemeExtension) enabling future skins like
/// "Hand-Drawn Sticker" without duplicating business screens.
class AppSkinData extends ThemeExtension<AppSkinData> {
  final String skinId;
  final double cardRadius;
  final double cardBorderWidth;
  final Color cardBorderColor;
  final List<BoxShadow> cardShadows;
  final bool useStickerStyle;

  const AppSkinData({
    required this.skinId,
    required this.cardRadius,
    required this.cardBorderWidth,
    required this.cardBorderColor,
    required this.cardShadows,
    this.useStickerStyle = false,
  });

  static const AppSkinData brightMinimalLight = AppSkinData(
    skinId: 'bright_minimal',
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
  );

  static const AppSkinData brightMinimalDark = AppSkinData(
    skinId: 'bright_minimal_dark',
    cardRadius: 20,
    cardBorderWidth: 0.75,
    cardBorderColor: AppColors.darkBorder,
    cardShadows: [],
  );

  @override
  AppSkinData copyWith({
    String? skinId,
    double? cardRadius,
    double? cardBorderWidth,
    Color? cardBorderColor,
    List<BoxShadow>? cardShadows,
    bool? useStickerStyle,
  }) {
    return AppSkinData(
      skinId: skinId ?? this.skinId,
      cardRadius: cardRadius ?? this.cardRadius,
      cardBorderWidth: cardBorderWidth ?? this.cardBorderWidth,
      cardBorderColor: cardBorderColor ?? this.cardBorderColor,
      cardShadows: cardShadows ?? this.cardShadows,
      useStickerStyle: useStickerStyle ?? this.useStickerStyle,
    );
  }

  @override
  AppSkinData lerp(ThemeExtension<AppSkinData>? other, double t) {
    if (other is! AppSkinData) return this;
    return AppSkinData(
      skinId: t < 0.5 ? skinId : other.skinId,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t) ?? cardRadius,
      cardBorderWidth: lerpDouble(cardBorderWidth, other.cardBorderWidth, t) ?? cardBorderWidth,
      cardBorderColor: Color.lerp(cardBorderColor, other.cardBorderColor, t) ?? cardBorderColor,
      cardShadows: t < 0.5 ? cardShadows : other.cardShadows,
      useStickerStyle: t < 0.5 ? useStickerStyle : other.useStickerStyle,
    );
  }

  static double? lerpDouble(double a, double b, double t) => a + (b - a) * t;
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
  static ThemeData get light {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.background,
      primaryColor: AppColors.primary,
      colorScheme: const ColorScheme.light(
        primary: AppColors.primary,
        onPrimary: Color(0xFFFFFDF8),
        secondary: AppColors.olive,
        onSecondary: Color(0xFFFFFDF8),
        tertiary: AppColors.accent,
        surface: AppColors.surface,
        onSurface: AppColors.textPrimary,
        error: AppColors.danger,
      ),
      fontFamily: '.SF Pro Text',
      cupertinoOverrideTheme: const CupertinoThemeData(
        primaryColor: AppColors.primary,
        scaffoldBackgroundColor: AppColors.background,
        barBackgroundColor: Color(0xECF7F8FA),
      ),
      extensions: const [AppSkinData.brightMinimalLight],
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(color: AppColors.border, width: 0.8),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border, width: 0.6),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.2),
        ),
        labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
        hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 0.7,
        space: 0.7,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.primary,
        contentTextStyle: const TextStyle(
          color: Color(0xFFFFFDF8),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  static ThemeData get dark {
    const onDark = Color(0xFFF4EDE2);
    const onDarkMuted = Color(0xFFA8998B);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.darkBackground,
      primaryColor: AppColors.accent,
      extensions: const [AppSkinData.brightMinimalDark],
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFD68255),
        onPrimary: Color(0xFF1A1410),
        secondary: Color(0xFF88A47B),
        onSecondary: Color(0xFF181411),
        surface: AppColors.darkSurface,
        onSurface: onDark,
        error: Color(0xFFE2665A),
      ),
      fontFamily: '.SF Pro Text',
      cupertinoOverrideTheme: const CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: Color(0xFFD68255),
        scaffoldBackgroundColor: AppColors.darkBackground,
        barBackgroundColor: Color(0xEC181411),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkBackground,
        foregroundColor: onDark,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: onDark,
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(color: AppColors.darkBorder, width: 0.8),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.darkSurfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.darkBorder, width: 0.6),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFD68255), width: 1.2),
        ),
        labelStyle: const TextStyle(color: onDarkMuted, fontSize: 14),
        hintStyle: const TextStyle(color: onDarkMuted, fontSize: 14),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.darkBorder,
        thickness: 0.7,
        space: 0.7,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.darkSurfaceSoft,
        contentTextStyle: const TextStyle(
          color: onDark,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
