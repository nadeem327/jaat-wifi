import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:exp/api.dart';
import 'package:exp/free_banner.dart';
import 'package:exp/ui_state.dart';

AppData _d({
  String? state,
  String st = 'none',
  String? conn,
  int used = 0,
  int totalDays = 3,
  bool todayCol = false,
  int leftSecs = 3600,
}) {
  return AppData.fromJson({
    'name': 'Test',
    'mac': '02:aa:bb:cc:dd:01',
    'state': state,
    'conn': conn,
    'used': 0,
    'days': 0,
    'free': {
      'st': st,
      'used': used,
      'limit': 524288000,
      'left': leftSecs,
      'left_secs': leftSecs,
      'total_days': totalDays,
      'today_collected': todayCol,
    },
  });
}

Widget _wrap(Widget w) => MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: Scaffold(body: w),
    );

void main() {
  group('uiStateOf', () {
    test('paid', () {
      expect(uiStateOf(_d(state: 'active', st: 'none')), UiState.paid);
    });
    test('freeActive', () {
      expect(uiStateOf(_d(state: 'expired', st: 'active', conn: 'free')),
          UiState.freeActive);
    });
    test('freeDone', () {
      expect(uiStateOf(_d(state: 'expired', st: 'done', conn: 'free')),
          UiState.freeDone);
    });
    test('noneExpired', () {
      expect(uiStateOf(_d(state: 'expired', st: 'none', conn: 'splash')),
          UiState.noneExpired);
    });
    test('unknown (kuch bhi maloom nahi)', () {
      expect(uiStateOf(_d(state: 'preauth', st: 'none')), UiState.unknown);
      expect(uiStateOf(null), UiState.unknown);
    });
    test('offline sirf 3 fail + 20s baad', () {
      final old = DateTime.now().subtract(const Duration(seconds: 30));
      expect(uiStateOf(_d(state: 'expired', st: 'active'), netFails: 3, lastSync: old),
          UiState.offline);
      // 1 slow response UI nahi badalta
      expect(uiStateOf(_d(state: 'expired', st: 'active'), netFails: 1, lastSync: old),
          UiState.freeActive);
      // 3 fail lekin 5s pehle success hua tha -> offline nahi
      expect(
          uiStateOf(_d(state: 'expired', st: 'active'),
              netFails: 3, lastSync: DateTime.now().subtract(const Duration(seconds: 5))),
          UiState.freeActive);
    });
  });

  group('FreeBanner', () {
    testWidgets('paid -> kuch nahi', (t) async {
      await t.pumpWidget(_wrap(FreeBanner(d: _d(state: 'active'))));
      expect(find.text('Free 500MB Daily'), findsNothing);
    });

    testWidgets('freeActive -> progress + button nahi', (t) async {
      await t.pumpWidget(_wrap(FreeBanner(
          d: _d(state: 'expired', st: 'active', conn: 'free', used: 10485760))));
      expect(find.text('Free 500MB Daily'), findsOneWidget);
      expect(find.textContaining('Aaj collect: haan'), findsOneWidget);
      expect(find.text('Collect 500MB'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      // red alert nahi: banner ka Material primaryContainer ho (errorContainer nahi)
      final cs = ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true)
          .colorScheme;
      final m = t.widget<Material>(find
          .ancestor(
              of: find.textContaining('Aaj collect: haan'),
              matching: find.byType(Material))
          .first);
      expect(m.color, cs.primaryContainer);
      expect(m.color, isNot(cs.errorContainer));
    });

    testWidgets('freeActive + conn splash -> sirf banner, button nahi', (t) async {
      await t.pumpWidget(_wrap(FreeBanner(
          d: _d(state: 'expired', st: 'active', conn: 'splash'))));
      expect(find.text('Free 500MB Daily'), findsOneWidget);
      expect(find.text('Collect 500MB'), findsNothing);
    });

    testWidgets('freeDone -> exact text, button nahi', (t) async {
      await t.pumpWidget(_wrap(FreeBanner(
          d: _d(state: 'expired', st: 'done', conn: 'free', used: 524288000))));
      expect(find.text('You have collected today free quota.'), findsOneWidget);
      expect(find.text('Collect 500MB'), findsNothing);
    });

    testWidgets('noneExpired -> Collect 500MB', (t) async {
      await t.pumpWidget(_wrap(FreeBanner(
          d: _d(state: 'expired', st: 'none', conn: 'splash'))));
      expect(find.text('Collect 500MB'), findsOneWidget);
      expect(find.textContaining('Aaj collect: nahi'), findsOneWidget);
    });

  });
}