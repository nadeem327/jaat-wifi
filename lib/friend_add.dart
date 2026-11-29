import 'package:flutter/material.dart';

import 'api.dart';
import 'chat_friends_logic.dart';
import 'sync_service.dart';

/// Add friend — user sirf short ID daalta hai. Full `@id:matrix.lan` bhi
/// accept hota hai. Validation yahin, server par koi "room add" nahi:
/// existing 1:1 DM mil jaye to wohi khulti hai, warna naya DM banta hai.
/// Room ID / room name UI mein kabhi nahi dikhti.
Future<FriendRoom?> showAddFriendDialog({
  required BuildContext context,
  required MatrixSession session,
  SyncService? sync,
}) async {
  final svc = sync ?? SyncService.I;
  final ctrl = TextEditingController();
  String? error;
  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialog) => AlertDialog(
        title: const Text('Dost add karein'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Dost ki ID (e.g. m9f3a7c2d8e4b)',
                errorText: error,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                if (error != null) setDialog(() => error = null);
              },
              onSubmitted: (v) => Navigator.of(dialogContext).pop({'raw': v}),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop({'raw': ctrl.text}),
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
  final raw = result?['raw'] as String?;
  if (raw == null || !context.mounted) return null;

  final existingIds = svc.friendRooms.values
      .where((fr) => fr.friendId.isNotEmpty)
      .map((fr) => fr.friendId)
      .toList();
  final v = validateFriendInput(raw,
      myUserId: session.userId, existingUserIds: existingIds);

  if (v.status == FriendInputStatus.invalid ||
      v.status == FriendInputStatus.self) {
    _toast(context, v.error ?? 'ID galat hai');
    return null;
  }
  if (v.status == FriendInputStatus.duplicate) {
    for (final fr in svc.friendRooms.values) {
      if (fr.friendId.toLowerCase() == v.userId.toLowerCase()) {
        _toast(context, 'Ye dost pehle se add hai');
        return fr; // wohi chat khul jayegi
      }
    }
  }

  _toast(context, 'Dost dhoondh rahe hain...');
  // Dono network call try/catch mein — warna timeout/socket error par exception
  // bahar nikal jata hai aur "Dost dhoondh rahe hain..." snackbar atka rehta hai.
  bool exists = false;
  try {
    exists = await Api.mxUserExists(session.hs, session.token, v.localpart);
  } catch (_) {
    if (!context.mounted) return null;
    _toast(context, 'Server se connect nahi ho saka — dobara koshish karein');
    return null;
  }
  if (!context.mounted) return null;
  if (!exists) {
    _toast(context, 'Ye ID nahi mili');
    return null;
  }

  String? roomId;
  try {
    roomId = await Api.mxFindOrCreateDm(
      session.hs,
      session.token,
      myUserId: session.userId,
      friendUserId: v.userId,
      excludeRoomId: session.roomId,
    );
  } catch (_) {
    if (!context.mounted) return null;
    _toast(context, 'Chat shuru nahi ho saki — dobara koshish karein');
    return null;
  }
  if (!context.mounted) return null;
  if (roomId == null) {
    _toast(context, 'Chat shuru nahi ho saki — dobara koshish karein');
    return null;
  }
  return svc.addFriendRoom(roomId, friendId: v.userId);
}

void _toast(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));
}
