import 'package:flutter/material.dart';

import 'chat_theme.dart';

/// Typing indicator — `src/TypingIndicator/*` se port (MIT).
///
/// 45x35 bubble (radius 17) jismein 8px dots (radius 4) 2px gap par. Har dot
/// 320ms grow + 320ms shrink + 160ms rest = 800ms cycle; teen dots 0/150/300ms
/// ki der se shuru. Radius 1.33dp <-> 2.33dp (isliye full size par draw kar ke
/// scale hota hai).
class ChatTypingIndicator extends StatefulWidget {
  final Color bubble;
  final Color dot;

  const ChatTypingIndicator({
    super.key,
    required this.bubble,
    required this.dot,
  });

  @override
  State<ChatTypingIndicator> createState() => _ChatTypingIndicatorState();
}

class _ChatTypingIndicatorState extends State<ChatTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  static const int _growMs = 320;
  static const int _shrinkMs = 320;
  static const int _cycleMs = 800;
  static const double _minScale = 1.33 / 2.33;
  static const List<int> _offsets = [0, 150, 300];

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _cycleMs),
    )..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 0..1 — dot ka scale (1 = full).
  double _progress(int offsetMs) {
    var t = (_c.value * _cycleMs - offsetMs) % _cycleMs;
    if (t < 0) t += _cycleMs;
    if (t < _growMs) return t / _growMs;
    if (t < _growMs + _shrinkMs) return 1 - (t - _growMs) / _shrinkMs;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      width: ChatMetrics.typingWidth,
      height: ChatMetrics.typingHeight,
      decoration: BoxDecoration(
        color: widget.bubble,
        borderRadius: BorderRadius.circular(ChatMetrics.bubble),
      ),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final off in _offsets)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Transform.scale(
                  scale: _minScale + (1 - _minScale) * _progress(off),
                  child: Container(
                    width: ChatMetrics.typingDot,
                    height: ChatMetrics.typingDot,
                    decoration: BoxDecoration(
                      color: widget.dot,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}