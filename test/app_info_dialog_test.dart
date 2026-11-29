import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:exp/app_info_dialog.dart';
import 'package:exp/ui/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('appInfoLocalpart strips @ and homeserver', () {
    expect(appInfoLocalpart('@m705fa3d47ad8:matrix.lan'), 'm705fa3d47ad8');
    expect(appInfoLocalpart('m705fa3d47ad8'), 'm705fa3d47ad8');
    expect(appInfoLocalpart(''), '');
  });

  for (final size in <Size>[
    Size(320, 640), // chhota Android phone
    Size(1080, 1920), // bara phone
  ]) {
    testWidgets('info popup renders and copies ID at ${size.width}x${size.height}',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copied;
      const MethodChannel channel =
          MethodChannel('flutter/platform', JSONMethodCodec());
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(MaterialApp(
        theme: appLightTheme,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showAppInfoDialog(ctx,
                  userId: '@m705fa3d47ad8:matrix.lan'),
              child: const Text('open'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Your Personal ID'), findsOneWidget);
      expect(find.text('m705fa3d47ad8'), findsOneWidget);
      expect(find.text('How to Use Jaat WiFi'), findsOneWidget);
      expect(find.text('Step 1 – Connect to Jaat WiFi'), findsOneWidget);
      expect(find.text('Step 2 – Add Your Friend'), findsOneWidget);
      expect(find.text('Step 3 – Start Chatting'), findsOneWidget);
      expect(find.text('Step 4 – No Internet Required'), findsOneWidget);
      expect(find.text('Important Tip'), findsOneWidget);
      expect(find.text('JAAT WIFI'), findsOneWidget);
      expect(find.text('Simple, Fast & Local Communication.'), findsOneWidget);

      await tester.tap(find.text('Copy ID'));
      await tester.pumpAndSettle();
      expect(copied, 'm705fa3d47ad8');
      expect(find.text('ID Copied Successfully!'), findsOneWidget);

      await tester.tap(find.byTooltip('Band karein'));
      await tester.pumpAndSettle();
      expect(find.text('Your Personal ID'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
