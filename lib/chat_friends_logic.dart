/// Pure logic for friend (1:1) chats. No Flutter widgets, no network — so the
/// ID rules, display-name rules and preview/receipt rules can be unit tested.
library;

enum FriendInputStatus { invalid, self, duplicate, ok }

class FriendInputResult {
  const FriendInputResult({
    required this.status,
    this.localpart = '',
    this.userId = '',
    this.error,
  });

  final FriendInputStatus status;
  final String localpart;
  final String userId;
  final String? error;
}

/// Accepts `m705fa3d47ad8`, `  M705FA3D47AD8 `, `@m705fa3d47ad8:matrix.lan`
/// and returns one canonical localpart. `:matrix.lan` suffix hat-ta hai; kisi
/// aur domain (`@bob:example.org`) ka suffix NAHI hatta — aisi ID
/// validateFriendInput reject kar deti hai (warna `@bob:example.org:matrix.lan`
/// jaisi kharab ID ban jati thi).
String normalizeFriendId(String raw) {
  var s = raw.trim().toLowerCase();
  if (s.startsWith('@')) s = s.substring(1);
  final colon = s.indexOf(':');
  if (colon > 0) {
    final domain = s.substring(colon + 1);
    if (domain == 'matrix.lan') s = s.substring(0, colon);
  }
  return s;
}

String friendUserId(String localpart) => '@${normalizeFriendId(localpart)}:matrix.lan';

String shortIdFromUserId(String userId) => normalizeFriendId(userId);

/// Naye/unknown room ke members se asli 1:1 friend nikalo. Public/multi-member
/// room ya admin DM ko friend mat banao — sirf tab jab exactly ek "doosra"
/// member ho. `adminUserId` optional hai taake pure logic testable rahe.
String? friendIdFromMembers(
  Iterable<String> members,
  String myUserId, {
  String adminUserId = '@jaat:matrix.lan',
}) {
  // Dono taraf normalize — case/space ka farq 1:1 room ko group samajh leta tha.
  // Return original member string hi hota hai (caller full MXID expect karta hai).
  final my = normalizeFriendId(myUserId);
  final admin = normalizeFriendId(adminUserId);
  final matches = <String, String>{};
  for (final e in members) {
    final n = normalizeFriendId(e);
    if (n.isEmpty || n == my || n == admin) continue;
    matches[n] = e.trim();
  }
  if (matches.length != 1) return null;
  return matches.values.first;
}

/// /sync ke joined room ko usi cycle me timeline process karna sirf tab jab
/// uska friend ID pehle se confirm ho. Confirm hone se pehle group/public
/// room ka timeline chalana har sync par purana message notify karta hai aur
/// _since reset ho jata hai.
bool shouldProcessJoinedRoomNow({
  required String roomId,
  required String adminRoomId,
  required Set<String> confirmedRoomIds,
}) {
  if (roomId == adminRoomId) return false;
  return confirmedRoomIds.contains(roomId);
}

/// Same friend ke multiple rooms ke liye primary room choose karo.
/// Message count se decide nahi karna — history load ke sath count badalta hai
/// aur chat hub me visible chat flicker karti hai. Hamesha latest activity wali
/// room dikhao; tie par roomId deterministic tie-break hai.
class FriendRoomPick {
  const FriendRoomPick({
    required this.roomId,
    required this.lastTs,
    required this.messageCount,
  });

  final String roomId;
  final int lastTs;
  final int messageCount;
}

String pickPrimaryFriendRoom(Iterable<FriendRoomPick> rooms) {
  var best = const FriendRoomPick(roomId: '', lastTs: -1, messageCount: 0);
  for (final r in rooms) {
    if (r.lastTs > best.lastTs ||
        (r.lastTs == best.lastTs && r.roomId.compareTo(best.roomId) > 0)) {
      best = r;
    }
  }
  return best.roomId;
}

/// Local nickname first; otherwise ONLY the short ID. The word "Dost" is a
/// section label, never a person's name.
String friendDisplayName(String userId, {String? nickname}) {
  final n = (nickname ?? '').trim();
  return n.isNotEmpty ? n : shortIdFromUserId(userId);
}

FriendInputResult validateFriendInput(
  String raw, {
  required String myUserId,
  Iterable<String> existingUserIds = const [],
}) {
  final localpart = normalizeFriendId(raw);
  if (localpart.isEmpty) {
    return const FriendInputResult(status: FriendInputStatus.invalid, error: 'ID likhein');
  }
  // Kisi aur homeserver ka MXID paste hua to yahan reject — warna
  // friendUserId() uske aage `:matrix.lan` laga kar kharab ID bana deta hai.
  if (localpart.contains(':') || localpart.contains('@')) {
    return const FriendInputResult(status: FriendInputStatus.invalid, error: 'Galat ID');
  }
  final uid = friendUserId(localpart);
  if (uid == myUserId.toLowerCase()) {
    return const FriendInputResult(status: FriendInputStatus.self, error: 'Apni ID nahi daal sakte');
  }
  if (existingUserIds.any((id) => id.toLowerCase() == uid)) {
    return FriendInputResult(
      status: FriendInputStatus.duplicate,
      localpart: localpart,
      userId: uid,
    );
  }
  return FriendInputResult(status: FriendInputStatus.ok, localpart: localpart, userId: uid);
}

/// Last-message preview for the chat hub. Media gets a stable label instead of
/// a raw Matrix `body` like `image_2024.jpg`.
String friendPreview(Map<String, dynamic> content) {
  final mt = (content['msgtype'] ?? 'm.text').toString();
  switch (mt) {
    case 'm.image':
      return 'Photo';
    case 'm.video':
      return 'Video';
    case 'm.audio':
      return 'Voice message';
    case 'm.file':
      final b = (content['body'] ?? '').toString().trim();
      return b.isEmpty ? 'File' : b;
    default:
      return (content['body'] ?? '').toString().trim();
  }
}

/// One receipt marks every earlier event as seen. When the exact event id is
/// not in the room's list we fall back to the receipt timestamp.
bool seenByReceipt({
  required String eventId,
  required int ts,
  required String readEventId,
  required int readTs,
}) {
  if (readEventId.isNotEmpty) return eventId == readEventId || ts < readTs;
  return readTs > 0 && ts <= readTs;
}
