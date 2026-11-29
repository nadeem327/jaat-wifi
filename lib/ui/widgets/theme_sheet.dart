import 'package:flutter/material.dart';
import '../theme/theme_controller.dart';

class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.mode,
      builder: (_, m, __) => Material(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => showThemeSheet(context),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              switch (m) {
                ThemeMode.light => Icons.light_mode_outlined,
                ThemeMode.dark => Icons.dark_mode_outlined,
                ThemeMode.system => Icons.brightness_auto_outlined,
              },
              size: 22,
              color: cs.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showThemeSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => const _ThemeSheet(),
    );

class _ThemeSheet extends StatelessWidget {
  const _ThemeSheet();
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeController.instance.mode,
          builder: (_, cur, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Theme', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 14),
              Row(children: [
                _opt(context, 'Auto', Icons.brightness_auto_outlined, ThemeMode.system, cur),
                const SizedBox(width: 8),
                _opt(context, 'Light', Icons.light_mode_outlined, ThemeMode.light, cur),
                const SizedBox(width: 8),
                _opt(context, 'Dark', Icons.dark_mode_outlined, ThemeMode.dark, cur),
              ]),
              const SizedBox(height: 14),
              Text('Auto: phone ki system theme follow karti hai.',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _opt(BuildContext c, String label, IconData icon, ThemeMode m, ThemeMode cur) {
    final cs = Theme.of(c).colorScheme;
    final on = m == cur;
    return Expanded(
      child: Material(
        color: on ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => ThemeController.instance.set(m),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              Icon(icon, size: 26, color: on ? cs.onPrimaryContainer : cs.onSurfaceVariant),
              const SizedBox(height: 6),
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: on ? cs.onPrimaryContainer : cs.onSurface)),
            ]),
          ),
        ),
      ),
    );
  }
}
