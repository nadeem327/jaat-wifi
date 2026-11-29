import 'package:flutter_test/flutter_test.dart';
import 'package:exp/api.dart';
import 'package:exp/chat_friends_logic.dart';

void main() {
  group('unknown friend room discovery', () {
    test('/sync filter must include ALL rooms, not just cached ones', () {
      final filter = Api.syncFilterFor(const ['!admin:matrix.lan']);
      final room = filter['room'] as Map<String, dynamic>;
      // A rooms whitelist makes invites/messages from a newly added friend
      // invisible until that friend is added locally on this device too.
      expect(room.containsKey('rooms'), isFalse,
          reason: 'room whitelist blocks unknown friend rooms');
      expect(room['timeline'], isA<Map>());
      expect(filter['account_data'], containsPair('types', ['m.direct']));
    });

    test('friend id resolves only for a unique 1:1 member', () {
      const me = '@m705fa3d47ad8:matrix.lan';
      const friend = '@mfe93f6393755:matrix.lan';
      expect(friendIdFromMembers([me, friend], me), friend);
      expect(friendIdFromMembers([me, friend, '@third:matrix.lan'], me), isNull);
      expect(friendIdFromMembers([me, '@jaat:matrix.lan'], me), isNull);
      expect(friendIdFromMembers([me], me), isNull);
    });

    test('unknown group room is not timeline-processed before member check', () {
      const adminRoom = '!admin:matrix.lan';
      const groupRoom = '!wifi-chat:matrix.lan';
      final confirmed = <String>{};

      // A joined public room has a friendId of null. If its timeline is
      // processed first, every sync re-notifies old messages and resets
      // the /sync watermark -> repeated notifications forever.
      expect(
        shouldProcessJoinedRoomNow(
          roomId: groupRoom,
          adminRoomId: adminRoom,
          confirmedRoomIds: confirmed,
        ),
        isFalse,
      );

      // Once the room is confirmed as a 1:1 friend, normal processing resumes.
      confirmed.add(groupRoom);
      expect(
        shouldProcessJoinedRoomNow(
          roomId: groupRoom,
          adminRoomId: adminRoom,
          confirmedRoomIds: confirmed,
        ),
        isTrue,
      );

      expect(
        shouldProcessJoinedRoomNow(
          roomId: adminRoom,
          adminRoomId: adminRoom,
          confirmedRoomIds: confirmed,
        ),
        isFalse,
      );
    });

    test('duplicate friend rooms pick newest activity, not message count', () {
      // 5 rooms of the same friend exist on this device. Older rooms can hold
      // more cached messages after history load; picking by count made the
      // visible chat jump every time a room finished loading.
      final rooms = [
        const FriendRoomPick(
            roomId: '!old-many', lastTs: 1795428959323, messageCount: 50),
        const FriendRoomPick(
            roomId: '!newest', lastTs: 1795512489640, messageCount: 2),
        const FriendRoomPick(
            roomId: '!mid', lastTs: 1795433936305, messageCount: 50),
      ];
      expect(pickPrimaryFriendRoom(rooms), '!newest');
      expect(pickPrimaryFriendRoom(const []), '');
    });
  });
}
