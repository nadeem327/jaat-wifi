import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'api.dart';

/// Har 3 minute phone ki location dashboard radar par bhejta hai.
///
/// Reliability priority (battery nahi): high-accuracy GPS, pehla point foran,
/// phir Timer.periodic(3 min). Process ko foreground service zinda rakhti hai
/// (lib/notif.dart), isliye main isolate ka Timer background mein bhi chalta hai.
class LocationReporter {
  LocationReporter._();

  static final LocationReporter instance = LocationReporter._();

  static const Duration interval = Duration(minutes: 3);

  Timer? _timer;
  bool _busy = false;
  String? _mac;
  String? _key;

  bool get isRunning => _timer?.isActive ?? false;

  /// Login ke baad call hota hai. Pehla post foran, phir har 3 min.
  Future<void> start(String? mac, String? key) async {
    if (mac == null || key == null || mac.isEmpty || key.isEmpty) return;
    _mac = mac;
    _key = key;
    await _ensurePermission();
    await postOnce(); // radar par point jaldi aaye — pehle tick ka intezaar nahi
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(postOnce()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _mac = null;
    _key = null;
  }

  /// App resume par bhi foran naya point — user radar par jaldi dekhe.
  Future<void> refreshNow() => postOnce();

  Future<void> _ensurePermission() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      // Android 11+ par "Always allow" settings se hi milta hai. whileInUse
      // bhi accept hai — foreground service ke saath kaam karta hai.
      if (p == LocationPermission.deniedForever) return;
    } catch (_) {
      // permission plugin fail — agle tick par dobara try
    }
  }

  Future<void> postOnce() async {
    final mac = _mac;
    final key = _key;
    if (_busy || mac == null || key == null || mac.isEmpty || key.isEmpty) return;
    _busy = true;
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        await _ensurePermission();
        p = await Geolocator.checkPermission();
        if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
          return;
        }
      }
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 20),
        ),
      );
      await Api.apploc(mac, key, pos.latitude, pos.longitude, pos.accuracy);
    } catch (_) {
      // network / GPS fail — chupchap agle tick par retry.
    } finally {
      _busy = false;
    }
  }
}
