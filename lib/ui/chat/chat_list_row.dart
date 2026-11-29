import 'package:flutter/material.dart';

import 'chat_theme.dart';

/// Chat list ki row — `src/ChatList/ChatListCell.tsx` se port (MIT).
///
/// Layout (source ke exact numbers):
/// row 70 · avatar 52 @start 11 · text start 76 · name 16/500 · preview 15 ·
/// time 12 · badge 20.666 (radius 11.5) · divider inset 72 · pin 45° rotate.
class ChatListRow extends StatelessWidget {
  final String title;
  final String preview;
  final int unread;
  final bool pinned;
  final bool muted;
  final bool failed;
  final bool mine; // last message apna hai → checks
  final bool seen; // doosre ne padh liya
  final String timeText;
  final Widget avatar;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const ChatListRow({
    super.key,
    required this.title,
    required this.preview,
    required this.avatar,
    this.unread = 0,
    this.pinned = false,
    this.muted = false,
    this.failed = false,
    this.mine = false,
    this.seen = false,
    this.timeText = '',
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          height: ChatMetrics.rowHeight,
          child: Stack(
            children: [
              // content
              Positioned(
                left: 11,
                top: (ChatMetrics.rowHeight - 52) / 2,
                child: avatar,
              ),
              Positioned(
                left: 76,
                right: 15,
                top: 14,
                height: 20,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.0,
                                fontWeight: FontWeight.w500,
                                color: c.text,
                              ),
                            ),
                          ),
                          if (muted)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.volume_off_rounded,
                                size: 15,
                                color: c.textTertiary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (mine) _checks(c),
                    if (timeText.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          timeText,
                          style: TextStyle(fontSize: 12, color: c.textTertiary),
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: 76,
                right: 15,
                top: 38,
                height: 20.666,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.0,
                          color: unread > 0 ? c.textSecondary : c.textTertiary,
                        ),
                      ),
                    ),
                    if (pinned)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Transform.rotate(
                          angle: 0.7854, // 45°
                          child: Icon(
                            Icons.push_pin_outlined,
                            size: 16,
                            color: c.textTertiary,
                          ),
                        ),
                      ),
                    if (unread > 0) _badge(c),
                  ],
                ),
              ),
              // divider
              Positioned(
                left: 72,
                right: 0,
                bottom: 0,
                child: Container(height: 0.5, color: c.separator),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(ChatColors c) => Container(
    constraints: const BoxConstraints(minWidth: 20.666),
    height: 20.666,
    padding: const EdgeInsets.symmetric(horizontal: 6.333),
    decoration: BoxDecoration(
      color: c.accent,
      borderRadius: BorderRadius.circular(11.5),
    ),
    alignment: Alignment.center,
    child: Text(
      unread > 99 ? '99+' : '$unread',
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: c.onAccent,
      ),
    ),
  );

  Widget _checks(ChatColors c) => Padding(
    padding: const EdgeInsets.only(left: 6, right: 5),
    child: Icon(
      failed
          ? Icons.error_outline_rounded
          : (seen ? Icons.done_all_rounded : Icons.done_rounded),
      size: 16,
      color: failed ? c.error : (seen ? c.ticksRead : c.ticksSent),
    ),
  );
}

/// Avatar — photo ho to wahi, warna gradient + initials (shared.ts palette).
class ChatAvatar extends StatelessWidget {
  final String name;
  final String? imageUrl;
  final String? assetUrl;
  final double size;
  final int seed;

  const ChatAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.assetUrl,
    this.size = 52,
    this.seed = 0,
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final pal = c.avatarPalette;
    final palEnd = c.avatarPaletteEnd;
    final idx = (seed.abs() + name.hashCode.abs()) % pal.length;
    final radius = BorderRadius.circular(size / 2);

    if (assetUrl != null && assetUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          assetUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(c, pal, palEnd, idx, radius),
        ),
      );
    }
    if (imageUrl != null && imageUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: radius,
        child: Image.network(
          imageUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(c, pal, palEnd, idx, radius),
        ),
      );
    }
    return _fallback(c, pal, palEnd, idx, radius);
  }

  Widget _fallback(
    ChatColors c,
    List<Color> pal,
    List<Color> palEnd,
    int idx,
    BorderRadius radius,
  ) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal[idx], palEnd[idx]],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials(name),
        style: TextStyle(
          color: const Color(0xFFFFFFFF),
          fontSize: size * 0.38,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Naam se 1-2 letters (initials).
String initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s_]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1);
  return parts.first.substring(0, 1) + parts.last.substring(0, 1);
}
