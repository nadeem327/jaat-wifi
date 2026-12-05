import 'api.dart';

/// UI ka ek hi faisla — hero, pies, red alert, banner sab SIRF isi se chalein.
/// (Pehle har jagah alag `free.st`/`conn` check tha, isliye ek response par
/// hero "Free user" aur banner "Collect" dono ek saath dikh jate the.)
enum UiState { paid, freeActive, freeDone, noneExpired, offline, unknown }

/// `netFails` = lagataar fail poll, `lastSync` = aakhri successful info ka waqt.
/// Offline tab SIRF tab jab 3 lagataar fail + 20s se koi success nahi.
UiState uiStateOf(AppData? d, {int netFails = 0, DateTime? lastSync}) {
  if (d == null) return UiState.unknown;
  if (netFails >= 3 &&
      (lastSync == null ||
          DateTime.now().difference(lastSync).inSeconds > 20)) {
    return UiState.offline;
  }
  final st = (d.free['st'] ?? 'none') as String;
  final state = d.state ?? '';
  if (state == 'active') return UiState.paid;
  if (st == 'active') return UiState.freeActive;
  if (st == 'done') return UiState.freeDone;
  if (st == 'none' && (state == 'expired' || state == 'authenticated')) {
    return UiState.noneExpired;
  }
  return UiState.unknown;
}

/// seconds -> "3h 20m" / "20m" (banner ke liye).
String fmtLeftSecs(int s) {
  if (s <= 0) return '0m';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}