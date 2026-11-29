import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sync_service.dart';

// Friend 1:1 chat — simple screen. Bind karta hai FriendRoom.msgs (Phase 2)
// se aur sendToRoom() se message bhejta hai. Admin ChatScreen (1386 line) ko
// room-scoped banane ki jagah alag chhota screen — kam risk.
class FriendChatScreen extends StatefulWidget {
  final FriendRoom room;
  const FriendChatScreen({super.key, required this.room});
  @override
  State<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends State<FriendChatScreen> {
  final SyncService svc = SyncService.I;
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.room.msgs.addListener(_onMsgs);
    svc.activeFriendRoom.value = widget.room.roomId;
    svc.markFriendRead(widget.room.roomId);
    if (!widget.room.histLoaded) svc.loadFriendHistory(widget.room.roomId);
  }

  void _onMsgs() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    widget.room.msgs.removeListener(_onMsgs);
    if (svc.activeFriendRoom.value == widget.room.roomId) {
      svc.activeFriendRoom.value = '';
    }
    // Controllers dispose na hon to listeners app bhar zinda reh jate hain (leak).
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    svc.sendToRoom(widget.room.roomId, t);
    _input.clear();
  }

  // apni ID (localpart) dikhao + copy
  void _showMyId() {
    final ses = svc.session;
    final myId = ses?.userId ?? '';
    final lp = myId.replaceFirst('@', '').split(':').first;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Meri ID'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Dost ko yeh ID dein:', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            SelectableText(lp,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(myId, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: lp));
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Copy'),
          ),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Band')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final msgs = widget.room.msgs.value;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surfaceContainer,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: cs.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.room.displayName,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.info_outline, color: cs.onSurfaceVariant),
            tooltip: 'Meri ID',
            onPressed: _showMyId,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: msgs.isEmpty
                ? Center(child: Text('Koi message nahi — neeche likhein', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) {
                      final m = msgs[i];
                      final mine = m.mine;
                      return Align(
                        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
                          decoration: BoxDecoration(
                            color: mine ? cs.primary : cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            (m.c['body'] ?? '') as String,
                            style: TextStyle(color: mine ? cs.onPrimary : cs.onSurface, fontSize: 14),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    decoration: InputDecoration(
                      hintText: 'Message likhein...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: cs.surfaceContainerHighest,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _send,
                  icon: Icon(Icons.send, color: cs.onPrimary),
                  style: IconButton.styleFrom(backgroundColor: cs.primary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
