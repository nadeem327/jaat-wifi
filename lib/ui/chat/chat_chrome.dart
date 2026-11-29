import 'package:flutter/material.dart';

import 'chat_theme.dart';

/// Chat chrome — `ChatEmpty.tsx`, `ChatWallpaper.tsx`, `ChatListShimmer.tsx`
/// se port (MIT).
///
/// plain appearance mein wallpaper `isEnabled: false` hai, isliye background
/// sirf theme ka `background` rang hai — wallpaper widget wahi paint karta hai.

/// Wallpaper (plain = solid background).
class ChatWallpaper extends StatelessWidget {
  final Widget? child;

  /// Har outgoing message par ek step badhta hai (plain mein bekaar, sirf
  /// structure ke liye rakha hai).
  final int step;

  const ChatWallpaper({super.key, this.child, this.step = 0});

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    return ColoredBox(color: c.background, child: child);
  }
}

/// Khali chat ka card — service rang ka 260 max card, 14dp bold title +
/// help line, aur 112dp greeting sticker (tap par message ban jata hai).
class ChatEmpty extends StatelessWidget {
  final String title;
  final String text;

  /// Bada greeting (default 👋); null = sticker nahi.
  final String? greeting;
  final ValueChanged<String>? onPressGreeting;

  const ChatEmpty({
    super.key,
    this.title = 'No messages here yet...',
    this.text = 'Say hello 👋',
    this.greeting = '👋',
    this.onPressGreeting,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final hasSticker = greeting != null;
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: ChatMetrics.emptyCardMax),
        padding: const EdgeInsets.only(top: 8),
        decoration: BoxDecoration(
          color: c.dayPillBackground,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 18 / 14,
                  fontWeight: FontWeight.w700,
                  color: c.dayPillText,
                ),
              ),
            ),
            if (hasSticker)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 18 / 14,
                    color: c.dayPillText,
                  ),
                ),
              ),
            if (hasSticker)
              Padding(
                padding: const EdgeInsets.only(
                  top: 10,
                  bottom: 16,
                  left: 16,
                  right: 16,
                ),
                child: GestureDetector(
                  onTap: onPressGreeting == null
                      ? null
                      : () => onPressGreeting!(greeting!),
                  child: SizedBox(
                    width: ChatMetrics.emptySticker,
                    height: ChatMetrics.emptySticker,
                    child: Center(
                      child: Text(
                        greeting!,
                        style: const TextStyle(fontSize: 80, height: 96 / 80),
                      ),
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

/// Chat list ka shimmer placeholder (ChatListShimmer) — 7 rows, animated
/// gradient, avatar 52 circle + do text lines.
class ChatListShimmer extends StatefulWidget {
  final int rows;
  const ChatListShimmer({super.key, this.rows = 7});

  @override
  State<ChatListShimmer> createState() => _ChatListShimmerState();
}

class _ChatListShimmerState extends State<ChatListShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = chatColorsOf(context).surfaceAlt;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final hi = base.withValues(alpha: 0.55);
        return ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: widget.rows,
          itemBuilder: (_, i) => Container(
            height: ChatMetrics.rowHeight,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              children: [
                _Box(52, 52, base, hi, radius: 26),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Box(120, 12, base, hi, radius: 6),
                      const SizedBox(height: 7),
                      _Box(180, 12, base, hi, radius: 6),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Pehle do flat colors ke beech jump hota tha (shimmer jaisa nahi lagta tha).
  // Ab ek chaudi gradient band left→right slide karti hai — asli shimmer.
  Widget _Box(double w, double h, Color base, Color hi, {double radius = 6}) {
    final t = _c.value;
    final begin = -3.0 + 4.0 * t; // band screen se bahar se guzarta hai
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(begin, 0),
          end: Alignment(begin + 2, 0),
          colors: [base, hi, base],
          stops: const [0.0, 0.5, 1.0],
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}