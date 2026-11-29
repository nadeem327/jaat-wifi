import 'package:flutter/material.dart';

import 'chat_bubble.dart';
import 'chat_emoji.dart';
import 'chat_theme.dart';

/// Reaction pills + picker — `src/Reactions/*` se port (MIT).
///
/// Pill: 26pt capsule (radius 13), 8 left + 20 emoji box + 3 right (count ho to
/// 8 right), count 4 baad 12pt tabular. Chosen = solid accent + white text,
/// warna accent ka 15.6% background. Tap par 0.9 bounce (60ms in / 350ms out).
class ChatReactionPill extends StatefulWidget {
  final String emoji;
  final int count;
  final bool chosen;
  final Color background;
  final Color textColor;
  final VoidCallback? onTap;

  const ChatReactionPill({
    super.key,
    required this.emoji,
    required this.count,
    required this.chosen,
    required this.background,
    required this.textColor,
    this.onTap,
  });

  @override
  State<ChatReactionPill> createState() => _ChatReactionPillState();
}

class _ChatReactionPillState extends State<ChatReactionPill> {
  double _scale = 1;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.9),
      onTapUp: (_) => setState(() => _scale = 1),
      onTapCancel: () => setState(() => _scale = 1),
      onTap: widget.onTap,
      child: Transform.scale(
        scale: _scale,
        child: Container(
          height: ChatMetrics.reactionPillHeight,
          decoration: BoxDecoration(
            color: widget.background,
            borderRadius: BorderRadius.circular(ChatMetrics.reaction),
          ),
          padding: EdgeInsets.only(
            left: ChatMetrics.reactionPaddingH,
            right: widget.count > 0
                ? ChatMetrics.reactionPaddingH
                : 3,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: ChatMetrics.reactionEmojiBox,
                height: ChatMetrics.reactionEmojiBox,
                child: Center(
                  child: Text(
                    widget.emoji,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1,
                      color: widget.textColor,
                    ),
                  ),
                ),
              ),
              if (widget.count > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: ChatMetrics.reactionCountFont,
                      fontWeight: FontWeight.w500,
                      color: widget.textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bubble ke andar reaction pills ki row (wrap, 4pt gap).
class ChatReactions extends StatelessWidget {
  final List<ChatReaction> reactions;
  final bool mine;
  final ValueChanged<String>? onReactionPress;

  /// Text pills ke upar hai to top inset nahi chahiye.
  final bool hasContentAbove;

  const ChatReactions({
    super.key,
    required this.reactions,
    required this.mine,
    this.onReactionPress,
    this.hasContentAbove = false,
  });

  @override
  Widget build(BuildContext context) {
    if (reactions.isEmpty) return const SizedBox.shrink();
    final c = chatColorsOf(context);
    // Theme ke maujooda reaction tokens: reactionBackground (plain pill) +
    // reactionActiveBackground (accent ka 15% — chuna hua pill).
    final chosenBg = c.reactionActiveBackground;
    final plainBg = c.reactionBackground;
    final chosenText = c.accent;
    final plainText = mine ? c.outgoingMeta : c.incomingMeta;

    return Padding(
      padding: EdgeInsets.only(
        left: ChatMetrics.bubblePaddingH,
        right: ChatMetrics.bubblePaddingH,
        bottom: 7,
        top: hasContentAbove ? 0 : 6,
      ),
      child: Wrap(
        spacing: ChatMetrics.reactionGap,
        runSpacing: ChatMetrics.reactionGap,
        children: [
          for (final r in reactions)
            ChatReactionPill(
              emoji: r.emoji,
              count: r.count,
              chosen: r.chosen,
              background: r.chosen ? chosenBg : plainBg,
              textColor: r.chosen ? chosenText : plainText,
              onTap: onReactionPress == null ? null : () => onReactionPress!(r.emoji),
            ),
        ],
      ),
    );
  }
}

/// Long-press par khulne wala quick picker (6 emoji + chevron).
/// Chevron dabane par poora emoji grid khulta hai.
Future<String?> showChatReactionPicker(
  BuildContext context, {
  bool mine = false,
  List<String> emojis = const ['👍', '❤️', '😂', '😮', '😢', '👎'],
}) {
  final c = chatColorsOf(context);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ReactionBar(mine: mine, emojis: emojis, colors: c),
  );
}

class _ReactionBar extends StatelessWidget {
  final bool mine;
  final List<String> emojis;
  final ChatColors colors;
  const _ReactionBar({
    required this.mine,
    required this.emojis,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final bg = colors.emojiPopupBackground;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: const Color(0x33000000),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in emojis)
              _EmojiButton(
                emoji: e,
                colors: colors,
                onTap: () => Navigator.of(context).pop(e),
              ),
            _EmojiButton(
              icon: Icons.keyboard_arrow_right_rounded,
              colors: colors,
              onTap: () async {
                final picked = await showChatEmojiKeyboard(context);
                if (picked != null && context.mounted) {
                  Navigator.of(context).pop(picked);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EmojiButton extends StatelessWidget {
  final String? emoji;
  final IconData? icon;
  final ChatColors colors;
  final VoidCallback onTap;
  const _EmojiButton({
    this.emoji,
    this.icon,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: emoji != null
              ? Text(emoji!, style: const TextStyle(fontSize: 24))
              : Icon(icon, size: 24, color: colors.emojiIconSelected),
        ),
      ),
    );
  }
}