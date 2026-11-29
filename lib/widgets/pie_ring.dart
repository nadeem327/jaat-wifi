import 'dart:math' as math;
import 'package:flutter/material.dart';

// Official index.html ke "liquid glass ring" pies ka Flutter CustomPainter.
// viewBox 132x132, cx=66, cy=66, r=50 ring, r=33 inner.

class PieRing extends StatefulWidget {
  final double progress; // 0..1 (fill)
  final double redProgress; // 0..1 (usage cross overlay)
  final Color g1;
  final Color g2;
  final Color? red1;
  final Color? red2;

  const PieRing({
    super.key,
    required this.progress,
    this.redProgress = 0,
    required this.g1,
    required this.g2,
    this.red1,
    this.red2,
  });

  @override
  State<PieRing> createState() => _PieRingState();
}

class _PieRingState extends State<PieRing> with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
    _anim = CurvedAnimation(parent: _c, curve: Curves.easeOutQuart);
    _go(widget.progress, widget.redProgress);
  }

  @override
  void didUpdateWidget(covariant PieRing old) {
    super.didUpdateWidget(old);
    if ((old.progress - widget.progress).abs() > 0.06 ||
        (old.redProgress - widget.redProgress).abs() > 0.06) {
      _go(widget.progress, widget.redProgress);
    }
  }

  // Animation kahan se shuru ho (0 = khaali se). Pehle har update par 0 se
  // shuru hota tha, is liye ring peeche jump kar ke dobara bharti dikhti thi.
  double _from = 0;

  /// Animate ka current factor (0..1) — `_from` se 1 tak.
  double get _fill => _from + (1 - _from) * _anim.value;

  void _go(double p, double red) {
    _from = _c.value.clamp(0.0, 1.0);
    _c.stop();
    _c.value = 0;
    _c.forward(from: 0);
  }

  void replay() {
    _from = 0;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: replay,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, __) => CustomPaint(
          size: const Size(112, 112),
          painter: _PiePainter(
            progress: widget.progress * _fill,
            redProgress: widget.redProgress * _fill,
            g1: widget.g1,
            g2: widget.g2,
            red1: widget.red1,
            red2: widget.red2,
            cs: Theme.of(context).colorScheme,
          ),
        ),
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  final double progress;
  final double redProgress;
  final Color g1, g2;
  final Color? red1, red2;
  late final Color track, glass, shine, inner, head;
  _PiePainter({
    required this.progress,
    required this.redProgress,
    required this.g1,
    required this.g2,
    this.red1,
    this.red2,
    required ColorScheme cs,
  }) {
    track = cs.outlineVariant.withValues(alpha: .45);
    glass = cs.onSurface.withValues(alpha: .16);
    shine = cs.onSurface.withValues(alpha: .55);
    inner = cs.surfaceContainerHighest.withValues(alpha: .25);
    head = cs.onSurface;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const cx = 66.0, cy = 66.0;
    // scale size (112px widget)
    canvas.scale(size.width / 132.0);
    final paint = Paint();

    // outer track (shadow-ish)
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..color = track
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(cx, cy), 50, paint);

    // glass ring
    paint
      ..strokeWidth = 12.5
      ..color = glass
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(cx, cy), 50, paint);

    // lit arc (gradient)
    if (progress > 0.001) {
      final sweep = progress * 360.0;
      final rect = Rect.fromCircle(center: const Offset(cx, cy), radius: 50);
      final grad = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + 2 * math.pi,
        colors: [g1, g2, g1],
      ).createShader(rect);
      paint
        ..shader = grad
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, -math.pi / 2, sweep * math.pi / 180, false, paint);
      paint.shader = null;

      // red overlay (usage cross)
      if (redProgress > 0.001) {
        final redGrad = SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: -math.pi / 2 + 2 * math.pi,
          colors: [red1 ?? g1, red2 ?? g2, red1 ?? g1],
        ).createShader(rect);
        paint
          ..shader = redGrad
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(rect, -math.pi / 2, redProgress * 360 * math.pi / 180, false, paint);
        paint.shader = null;
      }

      // shine
      final shineRect = Rect.fromCircle(center: const Offset(cx, cy), radius: 47.5);
      paint
        ..color = shine
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(shineRect, -math.pi / 2, sweep * math.pi / 180, false, paint);

      // head dot at arc end
      final ang = -math.pi / 2 + sweep * math.pi / 180;
      final hx = cx + 50 * math.cos(ang);
      final hy = cy + 50 * math.sin(ang);
      paint
        ..style = PaintingStyle.fill
        ..color = head;
      canvas.drawCircle(Offset(hx, hy), 5, paint);
      paint
        ..color = head.withValues(alpha: .35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawCircle(Offset(hx, hy), 5, paint);
      paint.maskFilter = null;
    }

    // inner glass circle
    paint
      ..style = PaintingStyle.fill
      ..color = inner;
    canvas.drawCircle(const Offset(cx, cy), 33, paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = shine;
    canvas.drawCircle(const Offset(cx, cy), 33, paint);

    // small highlight arc (top-left inner)
    final hr = Rect.fromCircle(center: const Offset(cx, cy), radius: 28);
    paint
      ..color = shine
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(hr, -1.15, 0.9, false, paint);
  }

  @override
  bool shouldRepaint(covariant _PiePainter old) =>
      old.progress != progress ||
      old.redProgress != redProgress ||
      old.track != track ||
      old.glass != glass ||
      old.shine != shine ||
      old.inner != inner ||
      old.head != head ||
      old.g1 != g1 ||
      old.g2 != g2 ||
      old.red1 != red1 ||
      old.red2 != red2;
}
