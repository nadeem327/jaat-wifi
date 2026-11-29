import 'dart:math' as math;
import 'package:flutter/material.dart';

class CookieAvatar extends StatelessWidget {
  final double size;
  final Color color;
  final Widget? child; // photo / initial
  final int lobes;
  const CookieAvatar({super.key, this.size = 46, required this.color, this.child, this.lobes = 9});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(size: Size.square(size), painter: _CookiePainter(color, lobes)),
          if (child != null) child!,
        ]),
      );
}

class _CookiePainter extends CustomPainter {
  final Color color;
  final int n;
  _CookiePainter(this.color, this.n);
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final path = Path();
    for (var i = 0; i <= 200; i++) {
      final a = 2 * math.pi * i / 200;
      final r = s.width / 2 * .9 * (1 + .07 * math.cos(n * a));
      final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CookiePainter o) => o.color != color || o.n != n;
}
