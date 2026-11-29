import 'package:flutter_test/flutter_test.dart';

import 'package:exp/chat_friends_logic.dart';

void main() {
  group('friend ID input', () {
    test('short ID is trimmed and lowercased', () {
      expect(normalizeFriendId('  M705FA3D47AD8  '), 'm705fa3d47ad8');
    });

    test('full @id:matrix.lan ID is accepted and reduced to short ID', () {
      expect(normalizeFriendId('@m705fa3d47ad8:matrix.lan'), 'm705fa3d47ad8');
      expect(normalizeFriendId('@M705FA3D47AD8:MATRIX.LAN'), 'm705fa3d47ad8');
    });

    test('Matrix user id maps back to the same canonical user', () {
      expect(
        friendUserId(normalizeFriendId('@m705fa3d47ad8:matrix.lan')),
        '@m705fa3d47ad8:matrix.lan',
      );
    });

    test('empty input is rejected', () {
      final r = validateFriendInput('   ', myUserId: '@mAAA:matrix.lan');
      expect(r.status, FriendInputStatus.invalid);
      expect(r.error, 'ID likhein');
    });

    test('adding self is rejected', () {
      final r = validateFriendInput('@mAAA:matrix.lan',
          myUserId: '@mAAA:matrix.lan');
      expect(r.status, FriendInputStatus.self);
      expect(r.error, 'Apni ID nahi daal sakte');
    });

    test('already added friend is reported as duplicate with canonical id', () {
      final r = validateFriendInput('mBBB',
          myUserId: '@mAAA:matrix.lan',
          existingUserIds: const {'@mBBB:matrix.lan'});
      expect(r.status, FriendInputStatus.duplicate);
      expect(r.userId, '@mbbb:matrix.lan');
      expect(r.error, isNull);
    });

    test('valid new friend is accepted', () {
      final r = validateFriendInput('mBBB', myUserId: '@mAAA:matrix.lan');
      expect(r.status, FriendInputStatus.ok);
      expect(r.localpart, 'mBBB'.toLowerCase());
      expect(r.userId, '@mbbb:matrix.lan');
    });
  });

  group('friend display name', () {
    test('nickname wins when it is not blank', () {
      expect(
        friendDisplayName('@m705fa3d47ad8:matrix.lan', nickname: '  Ali  '),
        'Ali',
      );
    });

    test('blank nickname falls back to short ID, never the word Dost', () {
      final n = friendDisplayName('@m705fa3d47ad8:matrix.lan', nickname: '   ');
      expect(n, 'm705fa3d47ad8');
      expect(n.toLowerCase() == 'dost', isFalse);
    });
  });

  group('chat list preview', () {
    test('plain text body is used verbatim', () {
      expect(friendPreview({'msgtype': 'm.text', 'body': 'Salam'}), 'Salam');
    });

    test('media messages get a readable label', () {
      expect(friendPreview({'msgtype': 'm.audio', 'body': 'Voice message'}),
          'Voice message');
      expect(friendPreview({'msgtype': 'm.image', 'body': 'pic.jpg'}), 'Photo');
      expect(friendPreview({'msgtype': 'm.video', 'body': 'v.mp4'}), 'Video');
    });
  });

  group('seen ticks', () {
    test('message before receipt event is seen', () {
      expect(seenByReceipt(eventId: 'e1', ts: 100, readEventId: 'e2', readTs: 200),
          isTrue);
    });

    test('message after receipt event is not seen', () {
      expect(seenByReceipt(eventId: 'e3', ts: 300, readEventId: 'e2', readTs: 200),
          isFalse);
    });

    test('missing receipt event falls back to timestamp', () {
      expect(seenByReceipt(eventId: 'e1', ts: 100, readEventId: '', readTs: 200),
          isTrue);
    });
  });
}
