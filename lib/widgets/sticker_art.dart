import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Available hand-drawn die-cut vector stickers for the Hand-Drawn Sticker skin.
enum StickerGlyph {
  steamingPot,
  riceBowl,
  chefHat,
  menuNote,
}

/// Paints a subtle stationery dot-grid notebook canvas when the active skin
/// enables dot-grid paper (e.g. Hand-Drawn Sticker skin), and acts as a
/// zero-overhead pass-through in Bright Minimal mode.
class SkinPaperBackground extends StatelessWidget {
  final Widget child;

  const SkinPaperBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (!skin.isSticker) return child;
    return CustomPaint(
      painter: _DotGridPaperPainter(
        dotColor: skin.dotGridColor,
        spacing: 22,
        dotRadius: 1.15,
      ),
      child: child,
    );
  }
}

class _DotGridPaperPainter extends CustomPainter {
  final Color dotColor;
  final double spacing;
  final double dotRadius;

  const _DotGridPaperPainter({
    required this.dotColor,
    this.spacing = 22,
    this.dotRadius = 1.15,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dotColor.a == 0) return;
    final paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;
    final startX = spacing * 0.5;
    final startY = spacing * 0.5;
    for (double y = startY; y < size.height; y += spacing) {
      for (double x = startX; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), dotRadius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPaperPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.spacing != spacing ||
      oldDelegate.dotRadius != dotRadius;
}

/// Subtle translucent washi masking tape strip for taping cards onto the page
/// in Hand-Drawn Sticker mode.
class WashiTapeStrip extends StatelessWidget {
  final double width;
  final double height;
  final double angle;
  final Color? color;

  const WashiTapeStrip({
    super.key,
    this.width = 58,
    this.height = 16,
    this.angle = -0.05,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final fill = color ?? skin.tapeColor;
    final border = skin.cardBorderColor.withValues(alpha: 0.22);
    return Transform.rotate(
      angle: angle,
      child: CustomPaint(
        size: Size(width, height),
        painter: _WashiTapePainter(fillColor: fill, borderColor: border),
      ),
    );
  }
}

class _WashiTapePainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _WashiTapePainter({required this.fillColor, required this.borderColor});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(3, 0)
      ..lineTo(w - 3, 0)
      ..lineTo(w, h * 0.28)
      ..lineTo(w - 2.5, h * 0.52)
      ..lineTo(w, h * 0.78)
      ..lineTo(w - 3, h)
      ..lineTo(3, h)
      ..lineTo(0, h * 0.74)
      ..lineTo(2.5, h * 0.48)
      ..lineTo(0, h * 0.24)
      ..close();

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Subtle diagonal paper grain lines
    final stripePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.26)
      ..strokeWidth = 1.0;
    for (double x = 8; x < w - 4; x += 9) {
      canvas.drawLine(Offset(x, 1), Offset(x - 4, h - 1), stripePaint);
    }

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _WashiTapePainter oldDelegate) =>
      oldDelegate.fillColor != fillColor || oldDelegate.borderColor != borderColor;
}

/// Bespoke die-cut hand-drawn vector sticker with thick paper-white outline,
/// crisp charcoal marker linework, restrained warm gouache fills, and subtle tilt.
class HandDrawnSticker extends StatelessWidget {
  final StickerGlyph glyph;
  final double size;
  final double angle;
  final bool showDieCutBadge;

  const HandDrawnSticker({
    super.key,
    required this.glyph,
    this.size = 44,
    this.angle = -0.06,
    this.showDieCutBadge = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = context.skin;
    final badgeFill = isDark ? const Color(0xFF2D2924) : const Color(0xFFFFFDF8);
    final outlineColor = isDark ? const Color(0xFF7B7063) : const Color(0xFF26211D);
    final shadowColor = isDark ? const Color(0xFF0B0A08) : const Color(0xFF26211D);

    final art = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StickerGlyphPainter(
          glyph: glyph,
          inkColor: isDark ? const Color(0xFFF5EFE6) : const Color(0xFF26211D),
          creamFill: isDark ? const Color(0xFF3E3831) : const Color(0xFFFFFDF8),
          warmFill: isDark ? const Color(0xFF52493F) : const Color(0xFFF3E4CA),
          accentFill: skin.accentColor,
        ),
      ),
    );

    if (!showDieCutBadge) {
      return Transform.rotate(angle: angle, child: art);
    }

    return Transform.rotate(
      angle: angle,
      child: Container(
        width: size + 12,
        height: size + 12,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: badgeFill,
          borderRadius: BorderRadius.circular((size + 12) * 0.34),
          border: Border.all(color: outlineColor, width: 1.8),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              offset: const Offset(2.5, 2.5),
              blurRadius: 0,
            ),
          ],
        ),
        child: art,
      ),
    );
  }
}

class _StickerGlyphPainter extends CustomPainter {
  final StickerGlyph glyph;
  final Color inkColor;
  final Color creamFill;
  final Color warmFill;
  final Color accentFill;

  const _StickerGlyphPainter({
    required this.glyph,
    required this.inkColor,
    required this.creamFill,
    required this.warmFill,
    required this.accentFill,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final strokeW = math.max(1.5, s * 0.052);
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (glyph) {
      case StickerGlyph.steamingPot:
        _paintSteamingPot(canvas, s, ink);
      case StickerGlyph.riceBowl:
        _paintRiceBowl(canvas, s, ink);
      case StickerGlyph.chefHat:
        _paintChefHat(canvas, s, ink);
      case StickerGlyph.menuNote:
        _paintMenuNote(canvas, s, ink);
    }
  }

  void _paintSteamingPot(Canvas canvas, double s, Paint ink) {
    // Steam curls
    final steamPaint = Paint()
      ..color = accentFill
      ..style = PaintingStyle.stroke
      ..strokeWidth = ink.strokeWidth * 0.82
      ..strokeCap = StrokeCap.round;

    final steam1 = Path()
      ..moveTo(s * 0.38, s * 0.27)
      ..quadraticBezierTo(s * 0.33, s * 0.20, s * 0.39, s * 0.14);
    final steam2 = Path()
      ..moveTo(s * 0.52, s * 0.24)
      ..quadraticBezierTo(s * 0.57, s * 0.17, s * 0.51, s * 0.10);
    final steam3 = Path()
      ..moveTo(s * 0.65, s * 0.27)
      ..quadraticBezierTo(s * 0.69, s * 0.21, s * 0.64, s * 0.15);
    canvas.drawPath(steam1, steamPaint);
    canvas.drawPath(steam2, steamPaint);
    canvas.drawPath(steam3, steamPaint);

    // Side handles
    final leftHandle = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.11, s * 0.51, s * 0.14, s * 0.11),
      Radius.circular(s * 0.055),
    );
    final rightHandle = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.75, s * 0.51, s * 0.14, s * 0.11),
      Radius.circular(s * 0.055),
    );
    canvas.drawRRect(leftHandle, Paint()..color = warmFill);
    canvas.drawRRect(leftHandle, ink);
    canvas.drawRRect(rightHandle, Paint()..color = warmFill);
    canvas.drawRRect(rightHandle, ink);

    // Pot body
    final body = Path()
      ..moveTo(s * 0.21, s * 0.48)
      ..lineTo(s * 0.79, s * 0.48)
      ..lineTo(s * 0.76, s * 0.75)
      ..quadraticBezierTo(s * 0.75, s * 0.85, s * 0.63, s * 0.85)
      ..lineTo(s * 0.37, s * 0.85)
      ..quadraticBezierTo(s * 0.25, s * 0.85, s * 0.24, s * 0.75)
      ..close();
    canvas.drawPath(body, Paint()..color = warmFill);

    // Coral band on pot
    final bandRect = Rect.fromLTWH(s * 0.225, s * 0.62, s * 0.55, s * 0.10);
    canvas.save();
    canvas.clipPath(body);
    canvas.drawRect(bandRect, Paint()..color = accentFill);
    canvas.restore();
    canvas.drawPath(body, ink);

    // Lid dome
    final lid = Path()
      ..moveTo(s * 0.18, s * 0.48)
      ..quadraticBezierTo(s * 0.50, s * 0.29, s * 0.82, s * 0.48)
      ..close();
    canvas.drawPath(lid, Paint()..color = creamFill);
    canvas.drawPath(lid, ink);

    // Lid knob
    final knobCenter = Offset(s * 0.50, s * 0.35);
    canvas.drawCircle(knobCenter, s * 0.065, Paint()..color = accentFill);
    canvas.drawCircle(knobCenter, s * 0.065, ink);

    // Cute hand-drawn highlight stroke on pot
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = ink.strokeWidth * 0.7
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.30, s * 0.55), Offset(s * 0.30, s * 0.72), shine);
  }

  void _paintRiceBowl(Canvas canvas, double s, Paint ink) {
    // Chopsticks resting diagonally
    final stick1 = Paint()
      ..color = warmFill
      ..strokeWidth = ink.strokeWidth * 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.44, s * 0.35), Offset(s * 0.86, s * 0.16), stick1);
    canvas.drawLine(Offset(s * 0.44, s * 0.35), Offset(s * 0.86, s * 0.16), ink);
    canvas.drawLine(Offset(s * 0.52, s * 0.40), Offset(s * 0.88, s * 0.28), stick1);
    canvas.drawLine(Offset(s * 0.52, s * 0.40), Offset(s * 0.88, s * 0.28), ink);

    // Fluffy rice mound
    final rice = Path()
      ..moveTo(s * 0.21, s * 0.50)
      ..quadraticBezierTo(s * 0.26, s * 0.28, s * 0.46, s * 0.31)
      ..quadraticBezierTo(s * 0.68, s * 0.28, s * 0.79, s * 0.50)
      ..close();
    canvas.drawPath(rice, Paint()..color = creamFill);
    canvas.drawPath(rice, ink);

    // Bowl foot
    final foot = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.36, s * 0.76, s * 0.28, s * 0.09),
      Radius.circular(s * 0.03),
    );
    canvas.drawRRect(foot, Paint()..color = warmFill);
    canvas.drawRRect(foot, ink);

    // Bowl body
    final bowl = Path()
      ..moveTo(s * 0.14, s * 0.48)
      ..lineTo(s * 0.86, s * 0.48)
      ..quadraticBezierTo(s * 0.83, s * 0.79, s * 0.50, s * 0.79)
      ..quadraticBezierTo(s * 0.17, s * 0.79, s * 0.14, s * 0.48)
      ..close();
    canvas.drawPath(bowl, Paint()..color = warmFill);

    // Coral accent rim stripe
    canvas.save();
    canvas.clipPath(bowl);
    canvas.drawRect(
      Rect.fromLTWH(s * 0.12, s * 0.53, s * 0.76, s * 0.09),
      Paint()..color = accentFill,
    );
    canvas.restore();
    canvas.drawPath(bowl, ink);

    // Tiny sesame dots on rice
    final dotPaint = Paint()..color = inkColor.withValues(alpha: 0.75);
    canvas.drawCircle(Offset(s * 0.38, s * 0.40), s * 0.02, dotPaint);
    canvas.drawCircle(Offset(s * 0.48, s * 0.38), s * 0.02, dotPaint);
    canvas.drawCircle(Offset(s * 0.57, s * 0.42), s * 0.02, dotPaint);
  }

  void _paintChefHat(Canvas canvas, double s, Paint ink) {
    // Puffy top cloud of chef hat
    final cloud = Path()
      ..moveTo(s * 0.26, s * 0.56)
      ..cubicTo(s * 0.12, s * 0.52, s * 0.13, s * 0.28, s * 0.31, s * 0.29)
      ..cubicTo(s * 0.35, s * 0.14, s * 0.65, s * 0.14, s * 0.69, s * 0.29)
      ..cubicTo(s * 0.87, s * 0.28, s * 0.88, s * 0.52, s * 0.74, s * 0.56)
      ..close();
    canvas.drawPath(cloud, Paint()..color = creamFill);
    canvas.drawPath(cloud, ink);

    // Pleat lines
    final pleat = Paint()
      ..color = inkColor.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = ink.strokeWidth * 0.75
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.42, s * 0.36), Offset(s * 0.44, s * 0.51), pleat);
    canvas.drawLine(Offset(s * 0.58, s * 0.36), Offset(s * 0.56, s * 0.51), pleat);

    // Hat base cuff
    final cuff = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.25, s * 0.55, s * 0.50, s * 0.27),
      Radius.circular(s * 0.07),
    );
    canvas.drawRRect(cuff, Paint()..color = warmFill);

    // Coral ribbon band
    canvas.save();
    canvas.clipRRect(cuff);
    canvas.drawRect(
      Rect.fromLTWH(s * 0.24, s * 0.67, s * 0.52, s * 0.08),
      Paint()..color = accentFill,
    );
    canvas.restore();
    canvas.drawRRect(cuff, ink);
  }

  void _paintMenuNote(Canvas canvas, double s, Paint ink) {
    final card = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.20, s * 0.18, s * 0.60, s * 0.68),
      Radius.circular(s * 0.09),
    );
    canvas.drawRRect(card, Paint()..color = creamFill);
    canvas.drawRRect(card, ink);

    // Top tape tab
    final tab = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.36, s * 0.12, s * 0.28, s * 0.11),
      Radius.circular(s * 0.03),
    );
    canvas.drawRRect(tab, Paint()..color = accentFill);
    canvas.drawRRect(tab, ink);

    // Doodle menu lines
    final line = Paint()
      ..color = inkColor.withValues(alpha: 0.75)
      ..strokeWidth = ink.strokeWidth * 0.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.32, s * 0.40), Offset(s * 0.68, s * 0.40), line);
    canvas.drawLine(Offset(s * 0.32, s * 0.54), Offset(s * 0.64, s * 0.54), line);
    canvas.drawLine(Offset(s * 0.32, s * 0.68), Offset(s * 0.56, s * 0.68), line);
  }

  @override
  bool shouldRepaint(covariant _StickerGlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.creamFill != creamFill ||
      oldDelegate.warmFill != warmFill ||
      oldDelegate.accentFill != accentFill;
}

/// Interactive skin preview card used in Settings -> Appearance -> Global Skin Picker.
class SkinPreviewCard extends StatelessWidget {
  final AppSkinPreset preset;
  final bool selected;
  final VoidCallback onTap;

  const SkinPreviewCard({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isStickerPreset = preset.id == AppSkinId.handDrawnSticker;
    final activeSkin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = activeSkin.surfaceColor;
    final borderColor = selected
        ? activeSkin.accentColor
        : activeSkin.cardBorderColor;
    final borderWidth = selected ? 2.0 : activeSkin.cardBorderWidth;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: activeSkin.isSticker
              ? [
                  BoxShadow(
                    color: selected
                        ? activeSkin.accentColor
                        : activeSkin.cardShadows.first.color,
                    offset: const Offset(2.5, 2.5),
                    blurRadius: 0,
                  ),
                ]
              : (selected
                  ? [
                      BoxShadow(
                        color: activeSkin.accentColor.withValues(alpha: 0.14),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const <BoxShadow>[]),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Live miniature UI preview canvas
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Container(
                height: 82,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: preset.previewCanvas,
                  border: Border.all(
                    color: isStickerPreset
                        ? preset.previewInk.withValues(alpha: 0.35)
                        : const Color(0xFFE6E8EE),
                    width: isStickerPreset ? 1.1 : 0.6,
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: CustomPaint(
                  painter: isStickerPreset
                      ? _DotGridPaperPainter(
                          dotColor: const Color(0xFFD6CBB7),
                          spacing: 12,
                          dotRadius: 0.85,
                        )
                      : null,
                  child: Stack(
                    children: [
                      // Mini card inside preview
                      Positioned(
                        left: 10,
                        right: 10,
                        top: 16,
                        bottom: 12,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
                          decoration: BoxDecoration(
                            color: preset.previewCard,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: isStickerPreset
                                  ? preset.previewInk
                                  : const Color(0xFFE6E8EE),
                              width: isStickerPreset ? 1.4 : 0.7,
                            ),
                            boxShadow: isStickerPreset
                                ? [
                                    BoxShadow(
                                      color: preset.previewInk,
                                      offset: const Offset(2, 2),
                                      blurRadius: 0,
                                    ),
                                  ]
                                : const [
                                    BoxShadow(
                                      color: Color(0x0D101828),
                                      blurRadius: 8,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: preset.previewInk,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Container(
                                      width: 32,
                                      height: 4.5,
                                      decoration: BoxDecoration(
                                        color: preset.previewInk.withValues(alpha: 0.25),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(height: 7),
                                    Row(
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: preset.previewAccent,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Container(
                                          width: 24,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: preset.previewInk.withValues(alpha: 0.18),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (isStickerPreset)
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CustomPaint(
                                    painter: _StickerGlyphPainter(
                                      glyph: StickerGlyph.steamingPot,
                                      inkColor: preset.previewInk,
                                      creamFill: preset.previewCard,
                                      warmFill: preset.previewTape,
                                      accentFill: preset.previewAccent,
                                    ),
                                  ),
                                )
                              else
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2F3F6),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (isStickerPreset)
                        Positioned(
                          top: 8,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: WashiTapeStrip(
                              width: 34,
                              height: 10,
                              angle: -0.04,
                              color: preset.previewTape,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    preset.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? activeSkin.inkColor : activeSkin.inkColor,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected ? activeSkin.accentSoftColor : activeSkin.surfaceSoftColor,
                    borderRadius: BorderRadius.circular(999),
                    border: activeSkin.isSticker
                        ? Border.all(
                            color: selected ? activeSkin.accentColor : activeSkin.pillBorderColor,
                            width: 1.0,
                          )
                        : null,
                  ),
                  child: Text(
                    selected ? '使用中' : preset.badge,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? activeSkin.accentColor : activeSkin.secondaryInkColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              preset.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: activeSkin.secondaryInkColor,
                height: 1.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
