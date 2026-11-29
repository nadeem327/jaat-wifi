import 'package:flutter/material.dart';

import '../../api.dart';
import 'chat_bubble.dart';
import 'chat_theme.dart';
import 'chat_ticks.dart';
import 'chat_unread.dart';

/// Din ka separator (day pill) — `src/components/DaySeparator` se port (MIT).
class ChatDayPill extends StatelessWidget {
  final String label;
  const ChatDayPill(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
          decoration: BoxDecoration(
            color: c.dayPillBackground,
            borderRadius: BorderRadius.circular(ChatMetrics.dayPill),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: ChatMetrics.dayFont,
              fontWeight: FontWeight.w500,
              color: c.dayPillText,
            ),
          ),
        ),
      ),
    );
  }
}

/// `Today` / `Yesterday` / `26 Nov 2026`.
String chatDayLabel(int ts) {
  if (ts <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  final now = DateTime.now();
  final a = DateTime(d.year, d.month, d.day);
  final b = DateTime(now.year, now.month, now.day);
  final diff = b.difference(a).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// Poori message list — bubbles + grouping + din separator + swipe-to-reply.
///
/// Data `ChatMsg` (lib/api.dart) se aata hai; kaun sa text/media/status dikhana
/// hai wo parent batata hai (builders), taake SyncService ka structure na badle.
class ChatMessageList extends StatelessWidget {
  final List<ChatMsg> msgs;
  final ScrollController? controller;
  final EdgeInsets padding;

  /// reverse = index 0 neeche (latest) — chat latest par khulti hai.
  final bool reverse;

  /// 'HH:MM' (12h ghadi).
  final String Function(ChatMsg m) timeOf;
  final String Function(ChatMsg m) textOf;
  final String? Function(ChatMsg m)? replyNameOf;
  final String? Function(ChatMsg m)? replyTextOf;
  final List<ChatReaction> Function(ChatMsg m)? reactionsOf;

  /// 'sent' | 'read' | 'fail' | '' — na do to pending/read se khud lag jata hai.
  final String Function(ChatMsg m)? statusOf;

  /// Media/voice/file ka widget (bubble ke andar). null = sirf text.
  final Widget? Function(BuildContext ctx, ChatMsg m) childOf;
  final void Function(ChatMsg m) onReply;
  final void Function(ChatMsg m) onLongPress;

  /// Is timestamp se aage ka pehla message "unread" hai — uske upar strip.
  final int? unreadFromTs;

  /// Reaction pill dabane par (emoji).
  final void Function(ChatMsg m, String emoji)? onReaction;

  /// Text mein URL ho to link card.
  final bool linkPreview;

  const ChatMessageList({
    super.key,
    required this.msgs,
    required this.timeOf,
    required this.textOf,
    required this.childOf,
    required this.onReply,
    required this.onLongPress,
    this.controller,
    this.padding = const EdgeInsets.symmetric(
      horizontal: ChatMetrics.screenEdge,
    ),
    this.replyNameOf,
    this.replyTextOf,
    this.reactionsOf,
    this.statusOf,
    this.reverse = false,
    this.unreadFromTs,
    this.onReaction,
    this.linkPreview = false,
  });

  /// Ek hi sender, 5 min ke andar → grouped (layout.ts: isSameGroup).
  static bool _sameGroup(ChatMsg a, ChatMsg b) =>
      a.mine == b.mine && (b.ts - a.ts).abs() <= 5 * 60 * 1000;

  @override
  Widget build(BuildContext context) {
    if (msgs.isEmpty) return const SizedBox.shrink();
    // Pehla unread message (chronological index) — strip usi ke upar.
    final firstUnreadIdx = unreadFromTs == null
        ? -1
        : msgs.indexWhere((m) => m.ts >= unreadFromTs!);
    return ListView.builder(
      controller: controller,
      reverse: reverse,
      padding: padding.copyWith(bottom: padding.bottom + 6),
      itemCount: msgs.length,
      itemBuilder: (ctx, i) {
        // reverse mein index 0 = latest, lekin grouping/din ka hisaab hamesha
        // waqt ke tarteeb (msgs) se hota hai.
        final idx = reverse ? msgs.length - 1 - i : i;
        final m = msgs[idx];
        final prev = idx > 0 ? msgs[idx - 1] : null;
        final next = idx + 1 < msgs.length ? msgs[idx + 1] : null;

        final newDay =
            prev == null || chatDayLabel(prev.ts) != chatDayLabel(m.ts);
        final groupedPrev = !newDay && _sameGroup(prev!, m);
        final groupedNext = next != null && _sameGroup(m, next);

        // "Unread Messages" strip — pehle unread message ke upar (sirf ek baar).
        final unreadHere = idx == firstUnreadIdx;

        final text = textOf(m);
        final big = _bigEmoji(text);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay) ChatDayPill(chatDayLabel(m.ts)),
            if (unreadHere) const ChatUnreadSeparator(),
            if (big)
              _bigEmojiMeta(
                ctx,
                m,
                text,
                status:
                    statusOf?.call(m) ??
                    (m.fail
                        ? 'fail'
                        : (m.mine ? (m.pending ? 'pending' : 'read') : '')),
                timeText: timeOf(m),
                groupedPrev: groupedPrev,
              )
            else
              _swipe(
                m,
                ChatBubble(
                  mine: m.mine,
                  text: text.isEmpty ? null : text,
                  timeText: timeOf(m),
                  status:
                      statusOf?.call(m) ??
                      (m.fail
                          ? 'fail'
                          : (m.mine ? (m.pending ? 'pending' : 'read') : '')),
                  groupedWithPrev: groupedPrev,
                  groupedWithNext: groupedNext,
                  child: childOf(ctx, m),
                  replyName: replyNameOf?.call(m),
                  replyText: replyTextOf?.call(m),
                  reactions: reactionsOf?.call(m) ?? const [],
                  onLongPress: () => onLongPress(m),
                  onReactionPress: onReaction == null
                      ? null
                      : (e) => onReaction!(m, e),
                  showLinkPreview: linkPreview,
                ),
              ),
          ],
        );
      },
    );
  }

  /// Dayen swipe (40dp+) = reply (source: SwipeToReply).
  Widget _swipe(ChatMsg m, Widget child) => GestureDetector(
    onHorizontalDragEnd: (d) {
      if ((d.primaryVelocity ?? 0) > 120) onReply(m);
    },
    behavior: HitTestBehavior.opaque,
    child: child,
  );

  /// Sirf emoji ka message (≤20) → bina bubble, bada (sharedBubble.bigEmojiMaxCount).
  static bool _bigEmoji(String t) {
    final s = t.trim();
    if (s.isEmpty || s.length > ChatMetrics.bigEmojiMaxCount) return false;
    // `\p{Emoji}` ASCII digits 0-9 aur '#'/'*' ko bhi match karta hai — warna
    // "2024" jaisa plain number bada emoji ban kar bina bubble dikhta tha.
    final nonSpace = s.replaceAll(RegExp(r'\s'), '');
    if (RegExp(r'^[0-9#*]+$').hasMatch(nonSpace)) return false;
    return RegExp(r'^[\p{Emoji}\s]+$', unicode: true).hasMatch(s);
  }

  /// Big-emoji ke neeche chhota time + tick (WhatsApp jaisa) — bubble nahi,
  /// sirf emoji bada + meta row. Status: '' | 'sent' | 'read' | 'pending' | 'fail'.
  Widget _bigEmojiMeta(
    BuildContext ctx,
    ChatMsg m,
    String text,
    {
    required String status,
    required String timeText,
    required bool groupedPrev,
  }) {
    final c = chatColorsOf(ctx);
    final metaColor = m.mine ? c.outgoingMeta : c.incomingMeta;

    Widget? icon;
    switch (status) {
      case 'fail':
        icon = Icon(Icons.error_outline_rounded, size: 13, color: c.error);
        break;
      case 'pending':
        icon = ChatPendingClock(color: metaColor);
        break;
      case 'read':
        icon = ChatTicks(checked: true, color: c.ticksRead);
        break;
      case 'sent':
        icon = ChatTicks(color: c.ticksSent);
        break;
    }

    return Padding(
      padding: EdgeInsets.only(
        top: groupedPrev
            ? ChatMetrics.withinGroup
            : ChatMetrics.betweenGroups,
        bottom: 2,
      ),
      child: Align(
        alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: () => onLongPress(m),
          child: Column(
            crossAxisAlignment: m.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, style: const TextStyle(fontSize: 40.8)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: icon,
                  ),
                  if (timeText.isNotEmpty)
                    Text(
                      timeText,
                      style: TextStyle(
                        fontSize: ChatMetrics.timeFont,
                        height: 1.0,
                        color: metaColor,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
