import 'package:flutter/material.dart';

// Legacy helpers only. Theme/colors live in ui/theme/ (M3 Expressive).
const jFont = 'PlusJakartaSans';

TextStyle jsty({
  double? size,
  FontWeight? weight,
  Color? color,
  double? height,
  FontStyle? style,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: jFont,
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    fontStyle: style,
    letterSpacing: letterSpacing,
  );
}

String fmtBytes(num b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = b.toDouble();
  while (v >= 1024 && i < 4) {
    v /= 1024;
    i++;
  }
  final s = v >= 100 ? v.toStringAsFixed(0) : (v >= 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(2));
  return '$s ${u[i]}';
}

String fmtDate(int unixSec) {
  final d = DateTime.fromMillisecondsSinceEpoch(unixSec * 1000);
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String durLabel(int sec) {
  final s = sec < 0 ? 0 : sec;
  if (s < 60) return '$s sec';
  final m = (s / 60).floor();
  if (m < 60) return '$m min';
  final h = (m / 60).floor();
  if (h < 24) return '${h}h ${m % 60}m';
  return '${(h / 24).floor()}d ${h % 24}h';
}

String hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String dayLabel(DateTime t) {
  final n = DateTime.now();
  final y = n.subtract(const Duration(days: 1));
  String dd(DateTime x) => '${x.day}/${x.month}/${x.year}';
  if (t.year == n.year && t.month == n.month && t.day == n.day) return 'Aaj';
  if (t.year == y.year && t.month == y.month && t.day == y.day) return 'Kal';
  return dd(t);
}

String agoLabel(int ms) {
  final sec = (ms / 1000).round();
  if (sec < 60) return '${sec}s';
  final m = (sec / 60).round();
  if (m < 60) return '${m}m';
  final h = (m / 60).round();
  if (h < 24) return '${h}h';
  return '${(h / 24).round()}d';
}
