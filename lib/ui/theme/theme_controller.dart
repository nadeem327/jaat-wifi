import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global, state-management se independent. Root par ValueListenableBuilder se sun-na.
class ThemeController {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  static const _key = 'theme_mode'; // 'system' | 'light' | 'dark'
  final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.system);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    switch (p.getString(_key)) {
      case 'light':
        mode.value = ThemeMode.light;
      case 'dark':
        mode.value = ThemeMode.dark;
      default:
        mode.value = ThemeMode.system;
    }
  }

  Future<void> set(ThemeMode m) async {
    mode.value = m;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
  }
}
