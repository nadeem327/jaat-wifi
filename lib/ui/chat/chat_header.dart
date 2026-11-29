import 'package:flutter/material.dart';

import 'chat_list_row.dart';
import 'chat_theme.dart';

/// Chat screen ka top bar — `src/ChatHeader.tsx` se port (MIT).
///
/// 56 bar · back 48 · avatar 42 (start 4) · text start 13 · title 18/500 ·
/// subtitle 14 (online/typing accent color mein).
class ChatHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool subtitleActive;
  final bool typing;
  final String? imageUrl;
  final String? assetUrl;
  final VoidCallback onBack;
  final VoidCallback? onPressTitle;
  final List<Widget> actions;

  const ChatHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
    this.subtitleActive = false,
    this.typing = false,
    this.imageUrl,
    this.assetUrl,
    this.onPressTitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    return Container(
      decoration: const BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 0.5,
            offset: Offset(0, 0.5),
          ),
        ],
      ),
      child: Material(
        color: c.surface,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    onPressed: onBack,
                    icon: Icon(Icons.arrow_back_rounded, color: c.text),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: onPressTitle,
                    child: Row(
                      children: [
                        if (imageUrl != null || title.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          ChatAvatar(
                            name: title,
                            imageUrl: imageUrl,
                            assetUrl: assetUrl,
                            size: 42,
                          ),
                        ],
                        const SizedBox(width: 13),
                        Expanded(child: _text(c)),
                      ],
                    ),
                  ),
                ),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _text(ChatColors c) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w500,
          color: c.text,
        ),
      ),
      if (typing)
        Text('typing…', style: TextStyle(fontSize: 14, color: c.accent))
      else if (subtitle != null)
        Text(
          subtitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            color: subtitleActive ? c.accent : c.textSecondary,
          ),
        ),
    ],
  );
}
