import 'package:flutter/material.dart';

import 'main_screen.dart';
import 'notif.dart';
import 'sync_service.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Har step alag try/catch — ek bhi fail ho (notification permission, platform
  // channel, bg service) to poora app blank screen par crash na ho; baqi steps
  // chalte rahein.
  try {
    await ThemeController.instance.load();
  } catch (_) {}
  try {
    await initNotifs();
  } catch (_) {}
  // foreground service: background mein process zinda -> sync + notifications
  // chalti rehti hain (app home/recents mein ho).
  try {
    await startBgService();
  } catch (_) {}
  // quick reply (status bar) -> chat send path (SyncService).
  setQuickReplyHandler((t) => SyncService.I.sendText(t));
  runApp(const JaatExpApp());
}

class JaatExpApp extends StatelessWidget {
  const JaatExpApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.mode,
      builder: (_, mode, __) => MaterialApp(
        title: 'JAAT WiFi',
        debugShowCheckedModeBanner: false,
        theme: appLightTheme,
        darkTheme: appDarkTheme,
        themeMode: mode,
        home: const MainScreen(),
      ),
    );
  }
}
