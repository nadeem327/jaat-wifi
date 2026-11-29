import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:exp/notif.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('jaat_chat');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('friend notification carries its own room id and title', () async {
    await showChatReply(
      'salam',
      title: 'JAAT WiFi — Ali',
      roomId: '!friend:matrix.lan',
      requestCode: 1002,
    );

    expect(calls, hasLength(1));
    expect(calls.first.method, 'showReplyNotif');
    expect(calls.first.arguments['body'], 'salam');
    expect(calls.first.arguments['roomId'], '!friend:matrix.lan');
    expect(calls.first.arguments['requestCode'], 1002);
    expect(calls.first.arguments['title'], contains('Ali'));
  });

  test('admin notification keeps legacy empty room id and id 1001', () async {
    await showAdminReply('admin reply');

    expect(calls, hasLength(1));
    expect(calls.first.arguments['roomId'], '');
    expect(calls.first.arguments['requestCode'], 1001);
    expect(calls.first.arguments['title'], contains('Admin reply'));
  });
}
