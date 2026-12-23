import 'dart:math' as math;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import 'common_widgets.dart';

/// Warm cream loose-leaf stationery card with subtle horizontal ruled lines
/// and optional left-edge binder punch holes.
class LinedPaperCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;
  final double borderWidth;
  final Color? backgroundColor;
  final bool showBinderHoles;
  final List<BoxShadow>? boxShadow;

  const LinedPaperCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 22,
    this.borderColor,
    this.borderWidth = 1.0,
    this.backgroundColor,
    this.showBinderHoles = true,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = skin.isDark;
    final bg = backgroundColor ??
        (isDark ? const Color(0xFF201E1B) : const Color(0xFFFAF7F0));
    final lineColor = isDark
        ? Colors.white.withValues(alpha: 0.055)
        : const Color(0xFF7D6B52).withValues(alpha: 0.085);
    final holeColor = isDark
        ? const Color(0xFF141311)
        : const Color(0xFFEDE6D8);
    final resolvedBorder = borderColor ??
        (isDark ? const Color(0xFF34302B) : const Color(0xFFE7DEC9));

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: resolvedBorder, width: borderWidth),
        boxShadow: boxShadow ??
            (isDark
                ? const <BoxShadow>[]
                : const [
                    BoxShadow(
                      color: Color(0x0A26211D),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ]),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _LinedPaperPainter(
          lineColor: lineColor,
          holeColor: holeColor,
          holeBorderColor: resolvedBorder.withValues(alpha: 0.55),
          showBinderHoles: showBinderHoles,
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class _LinedPaperPainter extends CustomPainter {
  final Color lineColor;
  final Color holeColor;
  final Color holeBorderColor;
  final bool showBinderHoles;

  const _LinedPaperPainter({
    required this.lineColor,
    required this.holeColor,
    required this.holeBorderColor,
    required this.showBinderHoles,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8;
    const spacing = 26.0;
    for (double y = spacing; y < size.height - 6; y += spacing) {
      canvas.drawLine(
        Offset(showBinderHoles ? 22 : 12, y),
        Offset(size.width - 12, y),
        linePaint,
      );
    }

    if (showBinderHoles) {
      final holeFill = Paint()..color = holeColor;
      final holeStroke = Paint()
        ..color = holeBorderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      for (double y = 32; y < size.height - 20; y += 34) {
        final center = Offset(11, y);
        canvas.drawCircle(center, 3.3, holeFill);
        canvas.drawCircle(center, 3.3, holeStroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinedPaperPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.holeColor != holeColor ||
      oldDelegate.holeBorderColor != holeBorderColor ||
      oldDelegate.showBinderHoles != showBinderHoles;
}

/// Centered die-cut circular food sticker with thick white border, soft shadow,
/// optional delicate dashed halo ring, and 4-point sparkle accents.
class DishStickerHero extends StatefulWidget {
  final String? imageUrl;
  final List<String> imageUrls;
  final String dishName;
  final List<String> tags;
  final double size;
  final bool showHalo;
  final bool showSparkles;

  const DishStickerHero({
    super.key,
    this.imageUrl,
    this.imageUrls = const [],
    required this.dishName,
    this.tags = const [],
    this.size = 148,
    this.showHalo = true,
    this.showSparkles = true,
  });

  @override
  State<DishStickerHero> createState() => _DishStickerHeroState();
}

class _DishStickerHeroState extends State<DishStickerHero> {
  int _pageIndex = 0;

  List<String> get _resolvedUrls {
    if (widget.imageUrls.isNotEmpty) return widget.imageUrls;
    if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty) {
      return [widget.imageUrl!];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = skin.isDark;
    final aura = resolveDishAuraStyle(widget.dishName, widget.tags);
    final urls = _resolvedUrls;
    final haloPad = (widget.showHalo || widget.showSparkles) ? 20.0 : 0.0;
    final outerSize = widget.size + haloPad * 2;
    final borderW = (widget.size * 0.032).clamp(3.0, 5.0);

    Widget fallbackArt = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [aura.darkTop, aura.darkBottom]
              : [aura.lightTop, aura.lightBottom],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        aura.motif,
        style: TextStyle(fontSize: (widget.size * 0.44).clamp(24.0, 68.0)),
      ),
    );

    Widget stickerMedia;
    if (urls.length > 1) {
      stickerMedia = PageView.builder(
        itemCount: urls.length,
        onPageChanged: (i) => setState(() => _pageIndex = i),
        itemBuilder: (_, idx) => AppImage(
          source: urls[idx],
          fit: BoxFit.cover,
          fallback: fallbackArt,
        ),
      );
    } else if (urls.length == 1) {
      stickerMedia = AppImage(
        source: urls.first,
        fit: BoxFit.cover,
        fallback: fallbackArt,
      );
    } else {
      stickerMedia = fallbackArt;
    }

    final stickerCircle = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark ? const Color(0xFF2B2824) : Colors.white,
        border: Border.all(
          color: isDark ? const Color(0xFFF3ECE0) : Colors.white,
          width: borderW,
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : aura.accent)
                .withValues(alpha: isDark ? 0.38 : 0.16),
            blurRadius: widget.size * 0.16,
            offset: Offset(0, widget.size * 0.06),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(child: stickerMedia),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: outerSize,
          height: outerSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.showHalo || widget.showSparkles)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _StickerHaloPainter(
                      ringColor: aura.accent.withValues(alpha: isDark ? 0.34 : 0.26),
                      sparkleColor: aura.accent.withValues(alpha: isDark ? 0.65 : 0.45),
                      showHalo: widget.showHalo,
                      showSparkles: widget.showSparkles,
                      innerRadius: widget.size * 0.5 + 8,
                    ),
                  ),
                ),
              stickerCircle,
            ],
          ),
        ),
        if (urls.length > 1) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(urls.length, (i) {
              final active = i == _pageIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: active ? 14 : 5,
                height: 5,
                decoration: BoxDecoration(
                  color: active
                      ? aura.accent
                      : aura.accent.withValues(alpha: 0.26),
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

class _StickerHaloPainter extends CustomPainter {
  final Color ringColor;
  final Color sparkleColor;
  final bool showHalo;
  final bool showSparkles;
  final double innerRadius;

  const _StickerHaloPainter({
    required this.ringColor,
    required this.sparkleColor,
    required this.showHalo,
    required this.showSparkles,
    required this.innerRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    if (showHalo) {
      final paint = Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      const dashCount = 34;
      const sweep = (math.pi * 2) / dashCount;
      final rect = Rect.fromCircle(center: center, radius: innerRadius);
      for (int i = 0; i < dashCount; i++) {
        canvas.drawArc(rect, i * sweep, sweep * 0.52, false, paint);
      }
    }

    if (showSparkles) {
      final sp = Paint()
        ..color = sparkleColor
        ..style = PaintingStyle.fill;
      final positions = [
        (angle: -2.45, dist: innerRadius + 10, r: 5.5),
        (angle: -0.62, dist: innerRadius + 9, r: 4.5),
        (angle: 0.72, dist: innerRadius + 11, r: 4.0),
        (angle: 2.38, dist: innerRadius + 9, r: 5.0),
      ];
      for (final p in positions) {
        final cx = center.dx + math.cos(p.angle) * p.dist;
        final cy = center.dy + math.sin(p.angle) * p.dist;
        _drawSparkle(canvas, Offset(cx, cy), p.r, sp);
      }
    }
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + r * 0.18, c.dy - r * 0.18, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + r * 0.18, c.dy + r * 0.18, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - r * 0.18, c.dy + r * 0.18, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - r * 0.18, c.dy - r * 0.18, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _StickerHaloPainter oldDelegate) =>
      oldDelegate.ringColor != ringColor ||
      oldDelegate.sparkleColor != sparkleColor ||
      oldDelegate.innerRadius != innerRadius ||
      oldDelegate.showHalo != showHalo ||
      oldDelegate.showSparkles != showSparkles;
}

/// Soft top-to-bottom gradient container tinted by a dish's category palette.
class DishAuraBackdrop extends StatelessWidget {
  final DishAuraStyle style;
  final Widget child;

  const DishAuraBackdrop({
    super.key,
    required this.style,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = skin.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? [style.darkTop, style.darkBottom, skin.canvasColor]
              : [style.lightTop, style.lightBottom.withValues(alpha: 0.48), skin.canvasColor],
          stops: const [0.0, 0.34, 0.72],
        ),
      ),
      child: child,
    );
  }
}

/// Small tilted pastel sticky-note card (mirrors nosh's "写点什么..." note).
class TiltedStickyNote extends StatelessWidget {
  final String? text;
  final String placeholder;
  final VoidCallback? onTap;
  final double angle;

  const TiltedStickyNote({
    super.key,
    this.text,
    this.placeholder = '写点什么...',
    this.onTap,
    this.angle = 0.06,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isDark = skin.isDark;
    final hasText = text != null && text!.trim().isNotEmpty;
    final bg = isDark ? const Color(0xFF3A2B24) : const Color(0xFFFCE9DC);
    final fg = isDark ? const Color(0xFFF5E6DA) : const Color(0xFF5D4638);

    final note = Transform.rotate(
      angle: angle,
      child: Container(
        constraints: const BoxConstraints(minWidth: 74, maxWidth: 108),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark
                ? const Color(0xFF5C453A)
                : const Color(0xFFF2D4BF),
            width: 0.9,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.09),
              blurRadius: 8,
              offset: const Offset(1, 3),
            ),
          ],
        ),
        child: Text(
          hasText ? text!.trim() : placeholder,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: hasText ? FontWeight.w600 : FontWeight.w500,
            color: hasText ? fg : fg.withValues(alpha: 0.65),
            height: 1.3,
          ),
        ),
      ),
    );

    if (onTap == null) return note;
    return TactilePress(
      onTap: onTap,
      semanticLabel: hasText ? text : placeholder,
      child: note,
    );
  }
}

/// Rounded rectangle with a custom-painted dashed border for camera/photo prompts.
class DashedViewfinderFrame extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color? color;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const DashedViewfinderFrame({
    super.key,
    required this.child,
    this.radius = 24,
    this.color,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final stroke = color ?? skin.mutedInkColor.withValues(alpha: 0.45);
    final bg = backgroundColor ??
        (skin.isDark
            ? Colors.white.withValues(alpha: 0.04)
            : skin.surfaceSoftColor.withValues(alpha: 0.55));

    final frame = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: stroke,
          radius: radius,
          strokeWidth: 1.6,
          dashLength: 8,
          gapLength: 6,
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );

    if (onTap == null) return frame;
    return TactilePress(onTap: onTap, child: frame);
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;
  final double dashLength;
  final double gapLength;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
    required this.dashLength,
    required this.gapLength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(strokeWidth / 2);
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Formats a [DateTime] into `YYYY-MM-DD`.
String formatDateIso(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// Horizontal 7-day Mon–Sun strip with active capsule, today ring,
/// accent dots for marked dates, and week navigation arrows.
class WeekDateStrip extends StatelessWidget {
  final DateTime weekStart; // Monday
  final String? selectedDate; // YYYY-MM-DD
  final Set<String> markedDates;
  final ValueChanged<String?> onSelectDate;
  final ValueChanged<DateTime> onChangeWeek;

  const WeekDateStrip({
    super.key,
    required this.weekStart,
    required this.selectedDate,
    required this.markedDates,
    required this.onSelectDate,
    required this.onChangeWeek,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isZh = useChinese(context);
    final labels = isZh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final todayIso = formatDateIso(DateTime.now());
    final monday = DateTime(weekStart.year, weekStart.month, weekStart.day);

    return Row(
      children: [
        _weekArrow(
          icon: CupertinoIcons.chevron_left,
          color: skin.mutedInkColor,
          onTap: () => onChangeWeek(monday.subtract(const Duration(days: 7))),
        ),
        Expanded(
          child: Row(
            children: List.generate(7, (i) {
              final day = monday.add(Duration(days: i));
              final iso = formatDateIso(day);
              final isSelected = selectedDate == iso;
              final isToday = iso == todayIso;
              final isMarked = markedDates.contains(iso);

              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelectDate(isSelected ? null : iso);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? skin.surfaceColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: isSelected
                          ? Border.all(
                              color: skin.cardBorderColor,
                              width: skin.isSticker ? 1.4 : 0.8,
                            )
                          : (isToday
                              ? Border.all(
                                  color: skin.inkColor.withValues(alpha: 0.25),
                                  width: 1.0,
                                )
                              : null),
                      boxShadow: isSelected ? skin.pillShadows : const [],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: isSelected || isToday
                                ? skin.inkColor
                                : skin.mutedInkColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected || isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected || isToday
                                ? skin.inkColor
                                : skin.secondaryInkColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          width: 4.5,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: isMarked
                                ? skin.accentColor
                                : Colors.transparent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        _weekArrow(
          icon: CupertinoIcons.chevron_right,
          color: skin.mutedInkColor,
          onTap: () => onChangeWeek(monday.add(const Duration(days: 7))),
        ),
      ],
    );
  }

  Widget _weekArrow({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Icon(icon, size: 14, color: color),
      ),
    );
  }
}

/// Clean nosh-style calendar bottom sheet picker.
Future<DateTime?> showNoshDatePickerSheet(
  BuildContext context, {
  required DateTime initialDate,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => CalendarDatePickerSheet(initialDate: initialDate),
  );
}

class CalendarDatePickerSheet extends StatefulWidget {
  final DateTime initialDate;

  const CalendarDatePickerSheet({super.key, required this.initialDate});

  @override
  State<CalendarDatePickerSheet> createState() =>
      _CalendarDatePickerSheetState();
}

class _CalendarDatePickerSheetState extends State<CalendarDatePickerSheet> {
  late DateTime _selected;
  late DateTime _displayMonth;

  @override
  void initState() {
    super.initState();
    _selected = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    _displayMonth = DateTime(_selected.year, _selected.month, 1);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isZh = useChinese(context);
    final year = _displayMonth.year;
    final month = _displayMonth.month;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekday = DateTime(year, month, 1).weekday;
    final now = DateTime.now();
    final todayIso = formatDateIso(now);
    final selectedIso = formatDateIso(_selected);
    final weekdays = isZh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Container(
      decoration: BoxDecoration(
        color: skin.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).padding.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: skin.cardBorderColor,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => setState(
                  () => _displayMonth = DateTime(year, month - 1, 1),
                ),
                child: Icon(CupertinoIcons.chevron_left,
                    size: 18, color: skin.inkColor),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    isZh ? '$year年$month月' : '$year-${month.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: skin.inkColor,
                    ),
                  ),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                onPressed: () {
                  final t = DateTime(now.year, now.month, now.day);
                  setState(() {
                    _selected = t;
                    _displayMonth = DateTime(t.year, t.month, 1);
                  });
                },
                child: Text(
                  isZh ? '今天' : 'Today',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: skin.accentColor,
                  ),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => setState(
                  () => _displayMonth = DateTime(year, month + 1, 1),
                ),
                child: Icon(CupertinoIcons.chevron_right,
                    size: 18, color: skin.inkColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: weekdays
                .map(
                  (w) => Expanded(
                    child: Center(
                      child: Text(
                        w,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: skin.mutedInkColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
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
              final date = DateTime(year, month, day);
              final iso = formatDateIso(date);
              final isSelected = iso == selectedIso;
              final isToday = iso == todayIso;

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selected = date);
                },
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected ? skin.inkColor : Colors.transparent,
                      shape: BoxShape.circle,
                      border: !isSelected && isToday
                          ? Border.all(color: skin.inkColor, width: 1.2)
                          : null,
                    ),
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: isSelected || isToday
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isSelected
                            ? (skin.isDark
                                ? const Color(0xFF141413)
                                : Colors.white)
                            : skin.inkColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          PrimaryPillButton(
            label: isZh ? '完成' : 'Done',
            onPressed: () => Navigator.of(context).pop(_selected),
          ),
        ],
      ),
    );
  }
}

/// 6-box segmented OTP input (nosh style) backed by a real TextField so
/// autofill, paste, keyboard navigation, and `tester.enterText` all work.
class SegmentedOtpField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final int length;
  final ValueChanged<String>? onChanged;

  const SegmentedOtpField({
    super.key,
    required this.controller,
    this.focusNode,
    this.label = '邮箱验证码',
    this.length = 6,
    this.onChanged,
  });

  @override
  State<SegmentedOtpField> createState() => _SegmentedOtpFieldState();
}

class _SegmentedOtpFieldState extends State<SegmentedOtpField> {
  late FocusNode _focusNode;
  bool _ownsFocusNode = false;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
    _focusNode.addListener(_onStateChange);
    widget.controller.addListener(_onStateChange);
  }

  @override
  void didUpdateWidget(covariant SegmentedOtpField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onStateChange);
      widget.controller.addListener(_onStateChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStateChange);
    _focusNode.removeListener(_onStateChange);
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  void _onStateChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final code = widget.controller.text;
    final hasFocus = _focusNode.hasFocus;
    final activeIdx = code.length.clamp(0, widget.length - 1);
    final boxBg = skin.isDark ? const Color(0xFF282522) : const Color(0xFFEFECE6);
    const activeBorder = Color(0xFFE59A28);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: skin.secondaryInkColor,
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _focusNode.requestFocus(),
          child: SizedBox(
            height: 50,
            child: Stack(
              children: [
                // Real editable TextField (transparent glyphs) for accessibility, autofill & testing
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.01,
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      keyboardType: TextInputType.number,
                      maxLength: widget.length,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      showCursor: false,
                      enableInteractiveSelection: false,
                      decoration: const InputDecoration(
                        counterText: '',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: widget.onChanged,
                    ),
                  ),
                ),
                // Visual 6 rounded-square slots
                IgnorePointer(
                  child: Row(
                    children: List.generate(widget.length, (i) {
                      final hasChar = i < code.length;
                      final isActive = hasFocus && i == activeIdx;
                      return Expanded(
                        child: Container(
                          height: 48,
                          margin: EdgeInsets.only(right: i < widget.length - 1 ? 8 : 0),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: hasChar ? skin.surfaceColor : boxBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isActive
                                  ? activeBorder
                                  : (hasChar
                                      ? skin.cardBorderColor
                                      : Colors.transparent),
                              width: isActive ? 1.8 : 1.0,
                            ),
                          ),
                          child: Text(
                            hasChar ? code[i] : '',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: skin.inkColor,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact top-left dropdown pill for switching app language mode.
class LanguageDropdownPill extends StatelessWidget {
  const LanguageDropdownPill({super.key});

  String _labelFor(BuildContext context, AppLanguageMode mode) {
    return switch (mode) {
      AppLanguageMode.system => copyFor(context, 'Language', '语言设定'),
      AppLanguageMode.zh => '简体中文',
      AppLanguageMode.en => 'English',
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.maybeOf(context);
    final current = state?.languageMode ?? AppLanguageMode.system;
    final skin = context.skin;

    return PopupMenuButton<AppLanguageMode>(
      tooltip: copyFor(context, 'Language', '语言设定'),
      initialValue: current,
      color: skin.surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: skin.cardBorderColor, width: 0.8),
      ),
      onSelected: (mode) {
        HapticFeedback.selectionClick();
        state?.setLanguageMode(mode);
      },
      itemBuilder: (ctx) => [
        for (final opt in const [
          (AppLanguageMode.system, '跟随系统'),
          (AppLanguageMode.zh, '简体中文'),
          (AppLanguageMode.en, 'English'),
        ])
          PopupMenuItem<AppLanguageMode>(
            value: opt.$1,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    opt.$2,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          current == opt.$1 ? FontWeight.w700 : FontWeight.w500,
                      color: skin.inkColor,
                    ),
                  ),
                ),
                if (current == opt.$1)
                  Icon(
                    CupertinoIcons.checkmark_alt_circle_fill,
                    size: 16,
                    color: skin.inkColor,
                  ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: skin.surfaceSoftColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: skin.pillBorderColor,
            width: skin.isSticker ? 1.2 : 0.7,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _labelFor(context, current),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: skin.inkColor,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              CupertinoIcons.chevron_up_chevron_down,
              size: 11.5,
              color: skin.secondaryInkColor,
            ),
          ],
        ),
      ),
    );
  }
}
