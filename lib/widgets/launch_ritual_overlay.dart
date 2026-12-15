import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';

/// A brief, tactile opening ritual played once on app launch:
/// bowl rises -> chopsticks settle across the rim -> warm steam draws upward
/// -> brand & tagline fade in -> airy veil dissolves into the live app.
class LaunchRitualOverlay extends StatefulWidget {
  final bool ready;
  final Widget child;
  final bool enabled;

  const LaunchRitualOverlay({
    super.key,
    required this.ready,
    required this.child,
    this.enabled = true,
  });

  @override
  State<LaunchRitualOverlay> createState() => _LaunchRitualOverlayState();
}

class _LaunchRitualOverlayState extends State<LaunchRitualOverlay>
    with SingleTickerProviderStateMixin {
  static const double _holdProgress = 0.78;

  late final AnimationController _controller;
  bool _dismissed = false;
  bool _waitingForReady = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
    _controller.addListener(_handleTick);
    _controller.addStatusListener(_handleStatus);

    if (!widget.enabled) {
      _dismissed = true;
    } else {
      _controller.forward();
    }
  }

  void _handleTick() {
    if (!widget.ready && _controller.value >= _holdProgress && !_waitingForReady) {
      _waitingForReady = true;
      _controller.stop();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && !_dismissed) {
      setState(() => _dismissed = true);
    }
  }

  @override
  void didUpdateWidget(covariant LaunchRitualOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && _waitingForReady && !_dismissed) {
      _waitingForReady = false;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTick);
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  double _interval(double t, double begin, double end, [Curve curve = Curves.easeOutCubic]) {
    if (t <= begin) return 0;
    if (t >= end) return 1;
    return curve.transform((t - begin) / (end - begin));
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_dismissed || !widget.enabled || (reduceMotion && widget.ready)) {
      return widget.child;
    }

    final skin = context.skin;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = skin.canvasColor;

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;

              final badgeIn = _interval(t, 0.0, 0.28, Curves.easeOutBack);
              final bowlIn = _interval(t, 0.04, 0.34, Curves.easeOutCubic);
              final chopsticksIn = _interval(t, 0.16, 0.48, Curves.easeOutBack);
              final steamIn = _interval(t, 0.32, 0.78, Curves.easeInOutCubic);
              final titleIn = _interval(t, 0.28, 0.58, Curves.easeOutCubic);
              final ruleIn = _interval(t, 0.40, 0.64, Curves.easeOutCubic);
              final taglineIn = _interval(t, 0.46, 0.74, Curves.easeOutCubic);
              final exitOut = _interval(t, 0.80, 1.0, Curves.easeInOutCubic);

              final veilOpacity = (1.0 - exitOut).clamp(0.0, 1.0);
              final veilScale = 1.0 + exitOut * 0.035;

              return IgnorePointer(
                ignoring: exitOut > 0.35,
                child: Opacity(
                  opacity: veilOpacity,
                  child: Transform.scale(
                    scale: veilScale,
                    child: ColoredBox(
                      key: const ValueKey('launch.ritual'),
                      color: bg,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Subtle warm radial glow behind the emblem
                          Container(
                            width: 260,
                            height: 260,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppColors.accent.withValues(
                                    alpha: (isDark ? 0.14 : 0.08) * bowlIn,
                                  ),
                                  bg.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                          // Main centered emblem + typography
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Transform.scale(
                                scale: 0.88 + 0.12 * badgeIn,
                                child: Container(
                                  width: 88,
                                  height: 88,
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1F1E1C) : AppColors.primary,
                                    borderRadius: BorderRadius.circular(24),
                                    border: isDark
                                        ? Border.all(
                                            color: Colors.white.withValues(alpha: 0.12),
                                            width: 1,
                                          )
                                        : null,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: (isDark ? 0.40 : 0.14) * badgeIn.clamp(0.0, 1.0),
                                        ),
                                        blurRadius: 24,
                                        offset: const Offset(0, 10),
                                      ),
                                    ],
                                  ),
                                  child: CustomPaint(
                                    painter: _TablejoLaunchEmblemPainter(
                                      bowlProgress: bowlIn,
                                      chopsticksProgress: chopsticksIn,
                                      steamProgress: steamIn,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                              Opacity(
                                opacity: titleIn.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, (1 - titleIn) * 10),
                                  child: Text(
                                    copyFor(context, 'Tablejo', '一桌人'),
                                    style: TextStyle(
                                      fontSize: 25,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: copyFor(context, 'en', 'zh') == 'zh' ? 2.2 : -0.4,
                                      color: skin.inkColor,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Container(
                                width: 22 * ruleIn,
                                height: 2.2,
                                decoration: BoxDecoration(
                                  color: AppColors.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              const SizedBox(height: 11),
                              Opacity(
                                opacity: taglineIn.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, (1 - taglineIn) * 8),
                                  child: Text(
                                    copyFor(
                                      context,
                                      'Pull up a chair for your favorite people',
                                      '为喜欢的人，留一双筷子',
                                    ),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.4,
                                      color: skin.secondaryInkColor,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TablejoLaunchEmblemPainter extends CustomPainter {
  final double bowlProgress;
  final double chopsticksProgress;
  final double steamProgress;

  const _TablejoLaunchEmblemPainter({
    required this.bowlProgress,
    required this.chopsticksProgress,
    required this.steamProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Minimalist rice bowl silhouette gliding softly into place
    if (bowlProgress > 0) {
      final dy = (1 - bowlProgress) * 7.0;
      canvas.save();
      canvas.translate(0, dy);

      final bowlPaint = Paint()
        ..color = Colors.white.withValues(alpha: bowlProgress.clamp(0.0, 1.0))
        ..style = PaintingStyle.fill;

      // Bowl body (semicircle arc + subtle rim curve)
      final bowlPath = Path()
        ..moveTo(w * 0.24, h * 0.56)
        ..quadraticBezierTo(w * 0.50, h * 0.62, w * 0.76, h * 0.56)
        ..cubicTo(w * 0.75, h * 0.74, w * 0.65, h * 0.80, w * 0.59, h * 0.81)
        ..lineTo(w * 0.59, h * 0.85)
        ..quadraticBezierTo(w * 0.50, h * 0.87, w * 0.41, h * 0.85)
        ..lineTo(w * 0.41, h * 0.81)
        ..cubicTo(w * 0.35, h * 0.80, w * 0.25, h * 0.74, w * 0.24, h * 0.56)
        ..close();
      canvas.drawPath(bowlPath, bowlPaint);

      // Delicate upper bowl rim arc (echoes the app icon silhouette)
      final rimPaint = Paint()
        ..color = Colors.white.withValues(alpha: bowlProgress.clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      final rimPath = Path()
        ..moveTo(w * 0.25, h * 0.53)
        ..quadraticBezierTo(w * 0.50, h * 0.45, w * 0.75, h * 0.53);
      canvas.drawPath(rimPath, rimPaint);

      canvas.restore();
    }

    // 2. Pair of chopsticks settling gently onto the bowl rim
    if (chopsticksProgress > 0) {
      final clamped = chopsticksProgress.clamp(0.0, 1.0);
      final slideX = (1 - chopsticksProgress) * 10.0;
      final slideY = (1 - chopsticksProgress) * -6.0;
      final angleOffset = (1 - chopsticksProgress) * -0.10;

      canvas.save();
      canvas.translate(w * 0.5 + slideX, h * 0.47 + slideY);
      canvas.rotate(angleOffset);
      canvas.translate(-w * 0.5, -h * 0.47);

      // Subtle dark cutout halo behind chopsticks for crisp overlap
      final cutoutPaint = Paint()
        ..color = const Color(0xFF141413).withValues(alpha: clamped * 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.4
        ..strokeCap = StrokeCap.round;

      final stickPaint = Paint()
        ..color = Colors.white.withValues(alpha: clamped)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;

      final p1a = Offset(w * 0.20, h * 0.54);
      final p1b = Offset(w * 0.80, h * 0.35);
      final p2a = Offset(w * 0.23, h * 0.58);
      final p2b = Offset(w * 0.81, h * 0.43);

      canvas.drawLine(p1a, p1b, cutoutPaint);
      canvas.drawLine(p2a, p2b, cutoutPaint);
      canvas.drawLine(p1a, p1b, stickPaint);
      canvas.drawLine(p2a, p2b, stickPaint);

      canvas.restore();
    }

    // 3. Two rising wisps of warm steam drawing smoothly upward
    if (steamProgress > 0) {
      final driftY = -3.0 * steamProgress;
      final steamOpacity = math.sin(steamProgress * math.pi * 0.82).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(0, driftY);

      final steamPaint = Paint()
        ..color = Color.lerp(Colors.white, AppColors.accentSoft, 0.25)!
            .withValues(alpha: (0.92 * steamOpacity).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;

      final leftWisp = Path()
        ..moveTo(w * 0.44, h * 0.38)
        ..cubicTo(w * 0.41, h * 0.32, w * 0.47, h * 0.27, w * 0.44, h * 0.21);
      final rightWisp = Path()
        ..moveTo(w * 0.54, h * 0.35)
        ..cubicTo(w * 0.51, h * 0.29, w * 0.57, h * 0.24, w * 0.54, h * 0.17);

      _drawPartialPath(canvas, leftWisp, steamProgress, steamPaint);
      _drawPartialPath(canvas, rightWisp, ((steamProgress - 0.12) / 0.88).clamp(0.0, 1.0), steamPaint);

      canvas.restore();
    }
  }

  void _drawPartialPath(Canvas canvas, Path path, double fraction, Paint paint) {
    if (fraction <= 0) return;
    for (final metric in path.computeMetrics()) {
      final extracted = metric.extractPath(0, metric.length * fraction.clamp(0.0, 1.0));
      canvas.drawPath(extracted, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TablejoLaunchEmblemPainter oldDelegate) {
    return oldDelegate.bowlProgress != bowlProgress ||
        oldDelegate.chopsticksProgress != chopsticksProgress ||
        oldDelegate.steamProgress != steamProgress;
  }
}
