import 'package:flutter/material.dart';

import 'sync_service.dart';

/// WhatsApp-style local rename. Nickname sirf is phone ki SharedPreferences
/// mein save hoti hai — Matrix par kuch bhi nahi bheja jaata.
Future<void> showRenameFriendDialog({
  required BuildContext context,
  required FriendRoom room,
  SyncService? sync,
}) async {
  final svc = sync ?? SyncService.I;
  final ctrl = TextEditingController(text: room.nickname);
  bool saved = false;
  try {
    saved = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Rename'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'ID',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.of(dialogContext).pop(true),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Save'),
              ),
            ],
          ),
        ) ??
        false;
    if (!saved) return;
    await svc.setFriendNickname(room.friendId, ctrl.text);
  } finally {
    // Top-level function hai — lifecycle hook nahi, isliye yahin dispose.
    ctrl.dispose();
  }
}
