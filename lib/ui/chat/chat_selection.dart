import 'package:flutter/material.dart';

import 'chat_theme.dart';

/// Selection mode bar — `src/components/SelectionBar.tsx` se port (MIT).
///
/// Composer ki jagah, wahi floating island (44 tall, radius 22, 7 sides, 4 upar):
/// close (48 wide) + count (18dp medium) + Copy / Forward / Delete (48 each).
class ChatSelectionBar extends StatelessWidget {
  final int count;
  final VoidCallback onClose;
  final List<ChatSelectionAction> actions;

  const ChatSelectionBar({
    super.key,
    required this.count,
    required this.onClose,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      color: c.inputBackground,
      padding: EdgeInsets.only(
        top: 4,
        left: ChatMetrics.screenEdge,
        right: ChatMetrics.screenEdge,
        bottom: ChatMetrics.inputToolbarPaddingV + bottom,
      ),
      child: Container(
        constraints: const BoxConstraints(
          minHeight: ChatMetrics.composerMinHeight,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ChatMetrics.inputField),
          border: Border.all(color: c.inputFieldBorder, width: 0.5),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          children: [
            _IconCell(
              icon: Icons.close_rounded,
              color: c.composerIcon,
              onTap: onClose,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  '$count',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: c.inputText,
                  ),
                ),
              ),
            ),
            for (final a in actions)
              _IconCell(
                icon: a.icon,
                color: a.destructive ? c.error : c.composerIcon,
                onTap: a.onPress,
              ),
          ],
        ),
      ),
    );
  }
}

class ChatSelectionAction {
  final IconData icon;
  final VoidCallback onPress;

  /// Delete jaisa action laal dikhta hai.
  final bool destructive;

  const ChatSelectionAction({
    required this.icon,
    required this.onPress,
    this.destructive = false,
  });
}

class _IconCell extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _IconCell({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ChatMetrics.selectionButtonWidth,
      height: ChatMetrics.composerMinHeight,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 24, color: color),
      ),
    );
  }
}