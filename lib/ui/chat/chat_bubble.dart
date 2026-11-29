import 'package:flutter/material.dart';

import 'chat_markdown.dart';
import 'chat_reactions.dart';
import 'chat_theme.dart';
import 'chat_ticks.dart';

/// Ek message ka bubble — `src/Bubble/*` se port (MIT).
///
/// Corners (layout.ts): 17 har taraf, grouped neighbour ki taraf 6, tail wali
/// taraf bottom 0. Media bubble (bina text) ke chaaron corners rounded, tail nahi.
class ChatBubble extends StatelessWidget {
  final bool mine;
  final String? text;
  final String timeText;

  /// 'sent' | 'read' | 'fail' | '' (fail par ! dikhta hai)
  final String status;
  final bool groupedWithPrev;
  final bool groupedWithNext;

  /// Media/voice/file ka widget (bubble ke andar).
  final Widget? child;

  /// Reply quote (naam + text).
  final String? replyName;
  final String? replyText;

  /// Reactions: emoji → count, aur kaunsa mera chuna hua.
  final List<ChatReaction> reactions;
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;

  /// Reaction pill dabane par (emoji).
  final ValueChanged<String>? onReactionPress;

  /// Text mein URL ho to neeche link card.
  final bool showLinkPreview;

  const ChatBubble({
    super.key,
    required this.mine,
    this.text,
    this.timeText = '',
    this.status = '',
    this.groupedWithPrev = false,
    this.groupedWithNext = false,
    this.child,
    this.replyName,
    this.replyText,
    this.reactions = const [],
    this.onLongPress,
    this.onTap,
    this.onReactionPress,
    this.showLinkPreview = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final hasText = (text != null && text!.trim().isNotEmpty);
    final isMediaOnly = !hasText && child != null;
    final hasTail = !groupedWithNext && !isMediaOnly;

    final outer = ChatMetrics.bubble;
    final near = ChatMetrics.bubbleGrouped;
    final top = groupedWithPrev ? near : outer;
    final bottom = hasTail ? 0.0 : (groupedWithNext ? near : outer);

    // Tail/grouped corner hamesha avatar wali side par: incoming (left) ka
    // bottomLeft, outgoing (right) ka bottomRight. Pehle dono ulta tha.
    final radius = BorderRadius.only(
      topLeft: Radius.circular(mine ? outer : top),
      topRight: Radius.circular(mine ? top : outer),
      bottomLeft: Radius.circular(mine ? outer : bottom),
      bottomRight: Radius.circular(mine ? bottom : outer),
    );

    final bg = mine ? c.outgoingBubble : c.incomingBubble;
    final fg = mine ? c.outgoingText : c.incomingText;
    final metaColor = mine ? c.outgoingMeta : c.incomingMeta;

    return Padding(
      padding: EdgeInsets.only(
        top: groupedWithPrev
            ? ChatMetrics.withinGroup
            : ChatMetrics.betweenGroups,
      ),
      child: GestureDetector(
        onLongPress: onLongPress,
        onTap: onTap,
        child: Row(
          mainAxisAlignment: mine
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth:
                    (MediaQuery.of(context).size.width) -
                    ChatMetrics.maxWidthInset,
              ),
              child: Container(
                padding: isMediaOnly
                    ? EdgeInsets.zero
                    : const EdgeInsets.only(
                        left: ChatMetrics.bubblePaddingH,
                        right: ChatMetrics.bubblePaddingH,
                        top: ChatMetrics.bubblePaddingV,
                        bottom: ChatMetrics.bubblePaddingBottom,
                      ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: radius,
                  boxShadow: mine
                      ? null
                      : [
                          BoxShadow(
                            color: const Color(0x1A182818),
                            blurRadius: 1,
                            offset: const Offset(0, 1),
                          ),
                        ],
                ),
                child: Column(
                  // Media-only mein neeche wali meta row (time+ticks) ko dayen
                  // karne ke liye end — warna row start par (left) chali jati
                  // aur voice pill ke bahar nazar aati thi.
                  crossAxisAlignment: isMediaOnly
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (replyName != null || replyText != null) _replyQuote(c),
                    if (child != null) child!,
                    if (isMediaOnly)
                      // Media (voice/video/file) — time + ticks bubble ke andar
                      // DAYEN neeche (WhatsApp jaisa). Pehle row start par thi
                      // aur rounded corner ke paas bahar jaisi lagti thi.
                      Padding(
                        padding: const EdgeInsets.only(
                            top: 2, right: 8, bottom: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_statusIcon(c, metaColor) != null)
                              _statusIcon(c, metaColor)!,
                            if (timeText.isNotEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.only(left: 2, bottom: 1),
                                child: Text(
                                  timeText,
                                  style: TextStyle(
                                    fontSize: ChatMetrics.timeFont,
                                    height: 1.0,
                                    color: metaColor,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (hasText) _textWithMeta(c, fg, metaColor),
                    if (showLinkPreview &&
                        hasText &&
                        _firstUrl(text!).isNotEmpty)
                      ChatLinkPreview(
                        url: _firstUrl(text!),
                        background: mine
                            ? c.outgoingOverlay
                            : c.surfaceAlt,
                        text: fg,
                        secondary: metaColor,
                        accent: mine ? c.outgoingText : c.incomingText,
                      ),
                    if (reactions.isNotEmpty)
                      ChatReactions(
                        reactions: reactions,
                        mine: mine,
                        onReactionPress: onReactionPress,
                        hasContentAbove: hasText || child != null,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _textWithMeta(ChatColors c, Color fg, Color metaColor) {
    final base = TextStyle(
      fontSize: ChatMetrics.messageFont,
      height: ChatMetrics.messageLine / ChatMetrics.messageFont,
      color: fg,
    );
    final meta = TextStyle(
      fontSize: ChatMetrics.timeFont,
      height: 1.0,
      color: metaColor,
    );
    final statusIcon = _statusIcon(c, metaColor);

    // Time aakhri line ke saath (inline) — Text.rich + trailing meta.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: ChatMarkdown(
            text: text ?? '',
            style: base,
            linkColor: mine ? c.outgoingText : c.incomingText,
            codeBackground: c.outgoingOverlay,
          ),
        ),
        const SizedBox(width: 6),
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (statusIcon != null) statusIcon,
              if (timeText.isNotEmpty) Text(timeText, style: meta),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _statusIcon(ChatColors c, Color metaColor) {
    if (status == 'fail') {
      return Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Icon(Icons.error_outline_rounded, size: 13, color: c.error),
      );
    }
    if (status == 'pending') {
      // Bheja ja raha hai — ghadi (ChatPendingClock).
      return Padding(
        padding: const EdgeInsets.only(right: 2),
        child: ChatPendingClock(color: metaColor),
      );
    }
    if (status == 'read') {
      return Padding(
        padding: const EdgeInsets.only(right: 2),
        child: ChatTicks(checked: true, color: c.ticksRead),
      );
    }
    if (status == 'sent') {
      return Padding(
        padding: const EdgeInsets.only(right: 2),
        child: ChatTicks(color: c.ticksSent),
      );
    }
    return null;
  }

  /// Text ka pehla http(s) URL (link preview ke liye).
  static String _firstUrl(String t) {
    final m = RegExp(r'https?://[^\s<>"]+').firstMatch(t);
    return m?.group(0) ?? '';
  }

  Widget _replyQuote(ChatColors c) {
    final line = mine ? c.outgoingReplyLine : c.incomingReplyLine;
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.only(left: 7),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: line, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replyName != null)
            Text(
              replyName!,
              style: TextStyle(
                fontSize: ChatMetrics.replyNameFont,
                fontWeight: FontWeight.w500,
                color: line,
              ),
            ),
          if (replyText != null)
            Text(
              replyText!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: ChatMetrics.replyTextFont,
                color: mine ? c.outgoingMeta : c.incomingMeta,
              ),
            ),
        ],
      ),
    );
  }

}

/// Reaction ka data (emoji + count + mera chuna hua).
class ChatReaction {
  final String emoji;
  final int count;
  final bool chosen;
  const ChatReaction(this.emoji, this.count, {this.chosen = false});
}
