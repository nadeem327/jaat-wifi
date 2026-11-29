import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:exp/update_installer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.jaat.wifi/update');

  test('native openApk bool result is accepted', () async {
    MethodCall? call;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async {
      call = c;
      return true;
    });

    final opened = await openApkForInstall(channel, '/cache/jaat-update.apk');

    expect(opened, isTrue);
    expect(call!.method, 'openApk');
    expect(call!.arguments['path'], '/cache/jaat-update.apk');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('null result means installer did not open', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async => null);

    expect(await openApkForInstall(channel, '/cache/x.apk'), isFalse);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
}
