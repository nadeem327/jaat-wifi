import 'package:flutter/material.dart';

import 'chat_theme.dart';

/// "Unread Messages" strip — `src/components/UnreadSeparator.tsx` se port (MIT).
///
/// 40dp cell; bar 27 tall, 7 upar, poori width; label 14dp bold center mein
/// (32 either side); arrow 10 right se. Bar par dono edges ki hairline shadow.
class ChatUnreadSeparator extends StatelessWidget {
  final String label;
  const ChatUnreadSeparator({super.key, this.label = 'Unread Messages'});

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    return SizedBox(
      height: ChatMetrics.unreadCellHeight,
      child: Stack(
        children: [
          Positioned(
            top: ChatMetrics.unreadBarTop,
            left: 0,
            right: 0,
            height: ChatMetrics.unreadBarHeight,
            child: Container(
              color: c.unreadSeparatorBackground,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 10, top: 2),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: c.unreadSeparatorArrow,
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 1),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: c.unreadSeparatorText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Neeche "scroll to bottom" button — source `useScrollToBottom` +
/// `scrollToBottomBackground/Icon/Badge`.
///
/// [visible] false ho to widget ghaib (AnimatedScale se). [unread] > 0 par
/// accent badge (number) dikhata hai.
class ChatScrollToBottom extends StatelessWidget {
  final bool visible;
  final int unread;
  final VoidCallback onTap;

  const ChatScrollToBottom({
    super.key,
    required this.visible,
    required this.unread,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    return Align(
      alignment: Alignment.bottomRight,
      child: AnimatedScale(
        scale: visible ? 1 : 0.001,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.scrollToBottomBackground,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0x1F000000),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 22,
                      color: c.scrollToBottomIcon,
                    ),
                    if (unread > 0)
                      Positioned(
                        right: 2,
                        top: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.onAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}