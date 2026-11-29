import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Full-width bar on a card's bottom edge.
/// First launch: zigzag draws left -> right (Material-progress feel),
/// then settles to one straight line ending at the card's right corner.
/// Later rebuilds/polls keep it straight (one-shot per app open).
class SettleLine extends StatefulWidget {
  final Color color;
  final double height;
  final int durationMs;

  const SettleLine({
    super.key,
    required this.color,
    this.height = 3,
    this.durationMs = 1300,
  });

  @override
  State<SettleLine> createState() => _SettleLineState();
}

class _SettleLineState extends State<SettleLine> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.durationMs),
    );
    _ctrl.forward(from: 0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final eased = Curves.easeOutCubic.transform(_ctrl.value);
        // Zigzag while drawing, flat by the time it reaches the right corner.
        final amp = 5.0 * (1 - eased);
        return SizedBox(
          width: double.infinity,
          height: widget.height,
          child: CustomPaint(
            painter: _LinePainter(
              drawn: eased,
              amp: amp,
              color: widget.color,
              head: eased < 1,
            ),
          ),
        );
      },
    );
  }
}

class _LinePainter extends CustomPainter {
  final double drawn;
  final double amp;
  final Color color;
  final bool head;

  const _LinePainter({
    required this.drawn,
    required this.amp,
    required this.color,
    required this.head,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.8);
    final path = Path();
    final mid = s.height / 2;
    const waves = 8.0;
    final end = (drawn * s.width).clamp(0.0, s.width);
    for (double x = 0; x <= end; x += 2) {
      final y = mid + amp * math.sin(x / s.width * waves * 2 * math.pi);
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (end > 0) path.lineTo(end, mid + amp * math.sin(end / s.width * waves * 2 * math.pi));
    canvas.drawPath(path, paint);

    // Leading dot while the bar is still travelling.
    if (head && end > 0) {
      canvas.drawCircle(
        Offset(end, mid + amp * math.sin(end / s.width * waves * 2 * math.pi)),
        2.2,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter o) =>
      o.drawn != drawn || o.amp != amp || o.color != color || o.head != head;
}
