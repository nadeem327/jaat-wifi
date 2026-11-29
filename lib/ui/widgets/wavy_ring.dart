import 'dart:math' as math;
import 'package:flutter/material.dart';

/// M3 Expressive style wavy circular progress. [progress] 0..1.
class WavyRing extends StatefulWidget {
  final double progress;
  final double size;
  final Color color;
  final Color trackColor;
  final String big;
  final String small;
  final Color textColor;
  final double bigFontSize;

  const WavyRing({
    super.key,
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.big,
    required this.small,
    required this.textColor,
    this.size = 100,
    this.bigFontSize = 30,
  });

  @override
  State<WavyRing> createState() => _WavyRingState();
}

class _WavyRingState extends State<WavyRing> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;
  double _shown = 0;
  bool _introDone = false; // app open hone par sirf ek dafa animate

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    _anim.addListener(() {
      if (mounted) setState(() => _shown = widget.progress * _anim.value);
    });
    _ctrl.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _shown = widget.progress);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _maybeStart() {
    if (_introDone || widget.progress <= 0) return;
    _introDone = true;
    _ctrl.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(WavyRing old) {
    super.didUpdateWidget(old);
    if (_introDone && !_ctrl.isAnimating) _shown = widget.progress;
    _maybeStart();
  }

  @override
  Widget build(BuildContext context) {
    final p = _shown.clamp(0.0, 1.0);
    // Android 17 / M3 Expressive jaisa first-launch pop-in.
    final scale = _ctrl.isAnimating ? 0.9 + 0.1 * _anim.value : 1.0;
    // Intro me zigzag zyada, phir "settle" ho kar normal (5) par aa jata hai.
    const baseAmp = 5.0;
    final amp = _ctrl.isAnimating ? baseAmp * (1 + 0.8 * (1 - _anim.value)) : baseAmp;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Transform.scale(
        scale: scale,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(widget.size),
              painter: _WavyPainter(p, widget.color, widget.trackColor, amp),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.big,
                    style: TextStyle(
                        color: widget.textColor,
                        fontSize: widget.bigFontSize,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        letterSpacing: -1)),
                const SizedBox(height: 3),
                Text(widget.small,
                    style: TextStyle(
                        color: widget.textColor.withValues(alpha: .8), fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WavyPainter extends CustomPainter {
  final double p;
  final double colorAmp;
  final Color color, track;
  _WavyPainter(this.p, this.color, this.track, this.colorAmp);

  @override
  void paint(Canvas canvas, Size s) {
    const stroke = 6.0, waves = 14.0, gap = 9 * math.pi / 180;
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 9;
    const start = -math.pi / 2;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    final prog = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    // Track arc: negative sweep (p ~0.95 se upar) ulta arc bana deta tha.
    final trackSweep = 2 * math.pi * (1 - p) - 2 * gap;
    if (trackSweep > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), start + 2 * math.pi * p + gap,
          trackSweep, false, trackPaint);
    }
    if (p > 0) {
      final path = Path();
      final n = (200 * p).ceil().clamp(2, 200);
      for (var i = 0; i <= n; i++) {
        final t = i / n;
        final a = start + 2 * math.pi * p * t;
        final rr = r + colorAmp * math.sin(waves * 2 * math.pi * p * t);
        final pt = Offset(c.dx + rr * math.cos(a), c.dy + rr * math.sin(a));
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, prog);
    }
  }

  @override
  bool shouldRepaint(_WavyPainter o) =>
      o.p != p || o.color != color || o.track != track || o.colorAmp != colorAmp;
}
