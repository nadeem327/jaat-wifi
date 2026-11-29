import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'app_info_dialog.dart';
import 'chat_friends_logic.dart';
import 'chat_screen.dart';
import 'friend_add.dart';
import 'friend_rename.dart';
import 'sync_service.dart';
import 'theme.dart';
import 'ui/chat/chat_chrome.dart';
import 'ui/chat/chat_list_row.dart';
import 'ui/widgets/cookie_avatar.dart';
import 'ui/widgets/m3_card.dart';
import 'ui/widgets/theme_sheet.dart';

/// Chats hub — Admin TOP par pinned, friend chats neeche. Room ID kabhi nahi
/// dikhti; sirf doston ke naam / last message / unread.
class ChatListScreen extends StatefulWidget {
  final MatrixSession session;
  const ChatListScreen({super.key, required this.session});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  final SyncService svc = SyncService.I;
  final List<ValueNotifier> _listens = [];
  static const _kAvatarUrl = 'jaat_my_avatar_url';
  String? _avatarUrl;
  bool _recovering = false;

  @override
  void initState() {
    super.initState();
    _loadAvatar();
    for (final n in [
      svc.unread,
      svc.adminOnline,
      svc.adminLastActiveAgo,
      svc.friendRoomsRev,
      svc.firstSyncDone,
      svc.consecFail,
      svc.sessionExpired,
    ]) {
      n.addListener(_onChange);
      _listens.add(n);
    }
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final n in _listens) {
      n.removeListener(_onChange);
    }
    super.dispose();
  }

  Future<void> _openAdmin() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatScreen(session: widget.session)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openFriend(FriendRoom fr) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ChatScreen(session: widget.session, friendRoomId: fr.roomId),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _addFriend() async {
    final fr = await showAddFriendDialog(
      context: context,
      session: widget.session,
      sync: svc,
    );
    if (!mounted || fr == null) return;
    await _openFriend(fr);
  }

  Future<void> _loadAvatar() async {
    final sp = await SharedPreferences.getInstance();
    final cached = sp.getString(_kAvatarUrl);
    if (!mounted || cached == null || cached.isEmpty) return;
    setState(() => _avatarUrl = cached);
    Map<String, dynamic> p;
    try {
      p = await Api.mxProfile(
        widget.session.hs,
        widget.session.token,
        widget.session.userId,
      );
    } catch (_) {
      // Cached avatar hi rehne do — net fail par unhandled exception na aaye.
      return;
    }
    final remote = p['avatar_url'] as String?;
    if (!mounted || remote == null || remote.isEmpty || remote == _avatarUrl) {
      return;
    }
    setState(() => _avatarUrl = remote);
    await sp.setString(_kAvatarUrl, remote);
  }

  Widget _myAvatar(double size) {
    final cs = Theme.of(context).colorScheme;
    final url = _avatarUrl;
    final thumb = url != null
        ? Api.mxAvatarThumbnailUrl(
            widget.session.hs,
            url,
            size: size.toInt() * 2,
          )
        : null;
    return CookieAvatar(
      size: size,
      color: cs.primaryContainer,
      child: ClipOval(
        child: thumb == null
            ? Icon(Icons.person, size: size * 0.6, color: cs.onPrimaryContainer)
            : Image.network(
                thumb,
                width: size,
                height: size,
                fit: BoxFit.cover,
                headers: {'Authorization': 'Bearer ${widget.session.token}'},
                errorBuilder: (_, __, ___) => Icon(
                  Icons.person,
                  size: size * 0.6,
                  color: cs.onPrimaryContainer,
                ),
              ),
      ),
    );
  }

  Future<void> _showMyProfile() async {
    final cs = Theme.of(context).colorScheme;
    final sid = shortIdFromUserId(widget.session.userId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _myAvatar(72),
              const SizedBox(height: 12),
              const Text(
                'User ID',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              SelectableText(
                sid,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _pickAvatar,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Profile photo badlein'),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Photo Matrix profile par save hoti hai.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickAvatar() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (picked == null || !mounted) return;
    try {
      final bytes = await picked.readAsBytes();
      final mime = (picked.mimeType ?? '').isEmpty
          ? 'image/jpeg'
          : picked.mimeType!;
      final mxc = await Api.mxUpload(
        widget.session.hs,
        widget.session.token,
        picked.name,
        mime,
        bytes,
      );
      final ok = await Api.mxSetAvatarUrl(
        widget.session.hs,
        widget.session.token,
        widget.session.userId,
        mxc,
      );
      if (!ok) throw Exception('avatar save fail');
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kAvatarUrl, mxc);
      if (!mounted) return;
      setState(() => _avatarUrl = mxc);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo update ho gayi')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Photo upload fail — dobara try karein')),
      );
    }
  }

  Future<void> _showChatActions(FriendRoom fr) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'rename') {
      await showRenameFriendDialog(context: context, room: fr, sync: svc);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await svc.deleteFriendChat(fr.roomId);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = svc.adminOnline.value;
    final last = svc.adminLastActiveAgo.value;
    final badge = svc.unread.value;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surfaceContainer,
        title: Text(
          'Chats',
          style: jsty(size: 18, weight: FontWeight.w800, color: cs.onSurface),
        ),
        actions: [
          IconButton(
            icon: _myAvatar(30),
            tooltip: 'My profile',
            onPressed: _showMyProfile,
          ),
          IconButton(
            icon: Icon(Icons.info_outline, color: cs.onSurfaceVariant),
            tooltip: 'Information & Help',
            onPressed: () =>
                showAppInfoDialog(context, userId: widget.session.userId),
          ),
          IconButton(
            icon: Icon(Icons.person_add_alt_1, color: cs.onSurfaceVariant),
            tooltip: 'Dost add karein',
            onPressed: _addFriend,
          ),
          const ThemeButton(),
        ],
      ),
      // Shimmer SIRF pehle /sync tak — uske baad khaali list bhi asli view
      // dikhati hai (pehle msgs khaali = hamesha shimmer = "loading poori nahi
      // hoti", khaas kar offline ya naye user par).
      body: !svc.firstSyncDone.value
          ? const ChatListShimmer()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (svc.sessionExpired.value)
                  _expiredBar(cs)
                else if (svc.consecFail.value >= 3)
                  _offlineBar(cs),
                Expanded(
                  // Admin chat HAMESHA top par pinned — naya user (koi message
                  // na ho) bhi admin row dekhta hai. ChatEmpty sirf dost list
                  // ke liye (jab na messages na dost hon).
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _adminRow(cs, on, last, badge),
                        const SizedBox(height: 14),
                        if (svc.friendRooms.isEmpty && svc.msgs.value.isEmpty)
                          const ChatEmpty(
                            title: 'Abhi koi chat nahi',
                            text: 'Admin ko message karein ya dost add karein',
                            greeting: null,
                          )
                        else
                          _friendList(cs),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// Session khatam (M_UNKNOWN_TOKEN). Pehle app chupke se naya account bana
  /// leti thi — ab user ko saaf dikhta hai aur login ka button user khud dabata
  /// hai (galti se naya account na bane).
  Widget _expiredBar(ColorScheme cs) => Container(
    width: double.infinity,
    color: cs.errorContainer,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(
      children: [
        Icon(Icons.key_off, size: 16, color: cs.onErrorContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Chat session khatam — dobara login karein',
            style: jsty(
              size: 12,
              weight: FontWeight.w600,
              color: cs.onErrorContainer,
            ),
          ),
        ),
        _recovering
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: cs.onErrorContainer,
                ),
              )
            : TextButton(
                onPressed: _recover,
                style: TextButton.styleFrom(
                  foregroundColor: cs.onErrorContainer,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                ),
                child: const Text('Dobara login'),
              ),
      ],
    ),
  );

  Future<void> _recover() async {
    if (_recovering) return;
    setState(() => _recovering = true);
    final ok = await svc.recoverSession();
    if (!mounted) return;
    setState(() => _recovering = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login nahi ho saka — net check karein')),
      );
    }
  }

  /// 3 lagataar sync fail = net nahi (splash / net band). Retry khud hota hai
  /// (loop har 3s), isliye sirf patli warning bar.
  Widget _offlineBar(ColorScheme cs) => Container(
    width: double.infinity,
    color: cs.errorContainer,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      children: [
        Icon(Icons.wifi_off, size: 16, color: cs.onErrorContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Connection nahi — dobara try ho raha hai…',
            style: jsty(
              size: 12,
              weight: FontWeight.w600,
              color: cs.onErrorContainer,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sectionLabel(String text, ColorScheme cs) => Text(
    text.toUpperCase(),
    style: jsty(
      size: 11,
      weight: FontWeight.w800,
      color: cs.onSurfaceVariant,
      letterSpacing: 1.2,
    ),
  );

  Widget _adminRow(ColorScheme cs, bool on, int last, int badge) {
    final lastMsg = svc.msgs.value.isEmpty ? null : svc.msgs.value.last;
    final adminTime = lastMsg?.ts ?? 0;
    final adminPreview = lastMsg == null
        ? (on
              ? 'online'
              : (last > 0 ? 'last seen · ${agoLabel(last)} ago' : 'last seen'))
        : friendPreview(lastMsg.c);
    // Feed: aakhri message apna hai? doosre ne padha? (double tick)
    final mine = lastMsg?.mine ?? false;
    final seen = mine && svc.isSeen(lastMsg!);
    return ChatListRow(
      title: 'Admin',
      preview: adminPreview,
      unread: badge,
      mine: mine,
      seen: seen,
      timeText: adminTime > 0
          ? agoLabel(DateTime.now().millisecondsSinceEpoch - adminTime)
          : '',
      avatar: ChatAvatar(
        name: 'Admin',
        assetUrl: 'assets/admin_avatar.png',
        size: 52,
      ),
      onTap: _openAdmin,
    );
  }

  Widget _friendList(ColorScheme cs) {
    final frs = svc.friendRooms.values.where((fr) => !fr.hidden).toList()
      ..sort((a, b) => b.lastTs.compareTo(a.lastTs));
    if (frs.isEmpty) {
      return M3Card(
        child: Column(
          children: [
            Icon(Icons.forum_outlined, size: 34, color: cs.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              'Abhi koi dost nahi',
              style: jsty(
                size: 13,
                weight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Add dabayein ya admin chat se dost add karein',
              style: jsty(size: 11, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return Column(children: [for (final fr in frs) _friendRow(fr)]);
  }

  /// Ek friend row — feed: aakhri message + unread + double tick.
  Widget _friendRow(FriendRoom fr) {
    final msgs = fr.msgs.value;
    final lastMsg = msgs.isEmpty ? null : msgs.last;
    final mine = lastMsg?.mine ?? false;
    final seen = mine && svc.isSeen(lastMsg!, roomId: fr.roomId);
    return ChatListRow(
      title: fr.displayName,
      preview: fr.lastMsg.isEmpty ? 'Chat shuru karein' : fr.lastMsg,
      unread: fr.unread,
      mine: mine,
      seen: seen,
      timeText: fr.lastTs > 0
          ? agoLabel(DateTime.now().millisecondsSinceEpoch - fr.lastTs)
          : '',
      avatar: ChatAvatar(name: fr.displayName, size: 52),
      onTap: () => _openFriend(fr),
      onLongPress: () => _showChatActions(fr),
    );
  }

  Widget _badge(ColorScheme cs, int count) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cs.error,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        style: jsty(size: 10, weight: FontWeight.w800, color: cs.onError),
      ),
    );
  }
}
