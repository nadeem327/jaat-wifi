import 'package:flutter/material.dart';
import '../../theme.dart';

/// Battery-Guru-inspired animated splash — lekin ORIGINAL design.
/// Kisi ka asset copy nahi (sirf design principles: logo entrance + name/tagline).
class AppSplash extends StatefulWidget {
  const AppSplash({super.key, this.durationMs = 1200});
  final int durationMs;

  @override
  State<AppSplash> createState() => _AppSplashState();
}

class _AppSplashState extends State<AppSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _textFade;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.durationMs),
    );
    // Logo: 0..55% (0→~660ms) scale 0.8→1.0 easeOutBack + fade in.
    _logoScale = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutBack),
    );
    _logoFade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.0, 0.5, curve: Curves.easeOut),
    );
    // Name + tagline: 10%..65% (thoda delay) fade in.
    _textFade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.1, 0.65, curve: Curves.easeOut),
    );
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final s = 0.8 + 0.2 * _logoScale.value;
              return Opacity(
                opacity: _logoFade.value,
                child: Transform.scale(
                  scale: s,
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cs.surfaceContainerHigh,
                      boxShadow: [
                        BoxShadow(
                          color: cs.primary.withValues(alpha: 0.35),
                          blurRadius: 44,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(12),
                    child: ClipOval(
                      child: Image.asset(
                        'assets/icon/icon.png',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Icon(Icons.wifi, size: 64, color: cs.primary),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 26),
          FadeTransition(
            opacity: _textFade,
            child: Column(
              children: [
                Text(
                  'JAAT WiFi',
                  style: jsty(size: 24, weight: FontWeight.w800, color: cs.onSurface),
                ),
                const SizedBox(height: 6),
                Text(
                  'Smart hotspot monitoring',
                  style: jsty(size: 13, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
