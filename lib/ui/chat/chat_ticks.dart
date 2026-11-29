import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Delivery ticks + sending clock — `src/components/Ticks.tsx` se port (MIT).
///
/// Ek check = sent, double = delivered/read. Check ek ghuma hua box hai jiska
/// sirf dayen + neeche border dikhta hai (SVG ki zaroorat nahi).
class ChatTicks extends StatelessWidget {
  /// `double` built-in type se takrao na ho isliye naam `checked` rakha hai.
  final bool checked;
  final Color color;

  /// Ek check ki visual height (default 9).
  final double size;

  const ChatTicks({
    super.key,
    this.checked = false,
    required this.color,
    this.size = 9,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size + 2,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _Check(color: color, size: size),
          if (checked)
            Transform.translate(
              offset: Offset(-size * 0.35, 0),
              child: _Check(color: color, size: size),
            ),
        ],
      ),
    );
  }
}

class _Check extends StatelessWidget {
  final Color color;
  final double size;
  const _Check({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size * 0.55, size),
      painter: _CheckPainter(color, math.max(1.5, (size * 0.16).roundToDouble())),
    );
  }
}

class _CheckPainter extends CustomPainter {
  final Color color;
  final double thickness;
  const _CheckPainter(this.color, this.thickness);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.square
      ..style = PaintingStyle.stroke;

    // Box ka center par 45deg ghuma kar right+bottom border = check.
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(math.pi / 4);
    final r = Rect.fromLTWH(
      -size.width / 2,
      -size.height / 2,
      size.width,
      size.height,
    );
    canvas.drawLine(
      Offset(r.right, r.top),
      Offset(r.right, r.bottom),
      paint,
    );
    canvas.drawLine(
      Offset(r.left, r.bottom),
      Offset(r.right, r.bottom),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.color != color || old.thickness != thickness;
}

/// Bhejte waqt ka ghadi: 1px ring, do round-cap hands.
/// Minute hand (3 lamba, up) 1.5s mein, hour hand (2.3, right) 4.5s mein ghoomta hai.
class ChatPendingClock extends StatefulWidget {
  final Color color;

  /// Face ka diameter (default 12).
  final double size;

  const ChatPendingClock({super.key, required this.color, this.size = 12});

  @override
  State<ChatPendingClock> createState() => _ChatPendingClockState();
}

class _ChatPendingClockState extends State<ChatPendingClock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  static const double _stroke = 1;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final centre = size / 2;
    const minute = 3.0;
    const hour = 2.3;
    final color = widget.color;

    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          // 1.5s = 1 turn; hour hand 3x slow.
          final minuteAngle = _c.value * 2 * math.pi;
          final hourAngle = minuteAngle / 3;
          return CustomPaint(
            painter: _ClockPainter(
              color: color,
              size: size,
              centre: centre,
              stroke: _stroke,
              minute: minute,
              hour: hour,
              minuteAngle: minuteAngle,
              hourAngle: hourAngle,
            ),
          );
        },
      ),
    );
  }
}

class _ClockPainter extends CustomPainter {
  final Color color;
  final double size;
  final double centre;
  final double stroke;
  final double minute;
  final double hour;
  final double minuteAngle;
  final double hourAngle;

  const _ClockPainter({
    required this.color,
    required this.size,
    required this.centre,
    required this.stroke,
    required this.minute,
    required this.hour,
    required this.minuteAngle,
    required this.hourAngle,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(Offset(centre, centre), centre - 0.5, ring);

    final hand = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    // Minute hand: centre se up (3).
    final mDir = Offset(math.sin(minuteAngle), -math.cos(minuteAngle));
    canvas.drawLine(
      Offset(centre, centre),
      Offset(centre + mDir.dx * minute, centre + mDir.dy * minute),
      hand,
    );

    // Hour hand: centre se dayen (2.3).
    final hDir = Offset(math.cos(hourAngle), math.sin(hourAngle));
    canvas.drawLine(
      Offset(centre, centre),
      Offset(centre + hDir.dx * hour, centre + hDir.dy * hour),
      hand,
    );
  }

  @override
  bool shouldRepaint(_ClockPainter old) =>
      old.minuteAngle != minuteAngle || old.color != color;
}