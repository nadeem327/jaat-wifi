import 'package:flutter_test/flutter_test.dart';

import 'package:exp/chat_notification_logic.dart';

void main() {
  group('incoming chat notification decision', () {
    test('own message never notifies', () {
      expect(
        shouldNotifyIncomingChat(
          mine: true,
          background: true,
          seeded: true,
          chatVisible: false,
        ),
        isFalse,
      );
    });

    test('foreground never notifies', () {
      expect(
        shouldNotifyIncomingChat(
          mine: false,
          background: false,
          seeded: true,
          chatVisible: false,
        ),
        isFalse,
      );
    });

    test('first sync seed never notifies old messages', () {
      expect(
        shouldNotifyIncomingChat(
          mine: false,
          background: true,
          seeded: false,
          chatVisible: false,
        ),
        isFalse,
      );
    });

    test('open chat for that friend never notifies', () {
      expect(
        shouldNotifyIncomingChat(
          mine: false,
          background: true,
          seeded: true,
          chatVisible: true,
        ),
        isFalse,
      );
    });

    test('background incoming from friend notifies', () {
      expect(
        shouldNotifyIncomingChat(
          mine: false,
          background: true,
          seeded: true,
          chatVisible: false,
        ),
        isTrue,
      );
    });
  });
}
