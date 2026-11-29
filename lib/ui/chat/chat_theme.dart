import 'package:flutter/material.dart';

/// Chat UI ke design tokens — `react-native-chat` (kesha-antonov) ki `plain`
/// appearance se 1:1 port kiye gaye hain (MIT).
///
/// Source: src/appearances/plain.ts + src/appearances/shared.ts
/// Values badalne ke liye sirf yeh file chhedni hai — widgets tokens parhte hain.
class ChatColors {
  final Color accent;
  final Color onAccent;
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color separator;

  final Color incomingBubble;
  final Color incomingText;
  final Color incomingMeta;
  final Color outgoingBubble;
  final Color outgoingText;
  final Color outgoingMeta;

  final Color error;
  final Color online;

  final Color inputBackground;
  final Color inputText;
  final Color placeholder;
  final Color inputFieldBorder;
  final Color composerIcon;

  final Color dayPillBackground;
  final Color dayPillText;

  final Color ticksSent;
  final Color ticksRead;

  final Color incomingReplyLine;
  final Color outgoingReplyLine;
  final Color outgoingOverlay;

  final Color reactionBackground;
  final Color reactionActiveBackground;

  /// Reaction pills ke rang (fromPalette: incomingReaction / outgoingReaction).
  final Color incomingReaction;
  final Color incomingReactionText;
  final Color incomingReactionTextChosen;
  final Color outgoingReaction;
  final Color outgoingReactionText;
  final Color outgoingReactionTextChosen;

  /// "Unread Messages" strip (UnreadSeparator.tsx).
  final Color unreadSeparatorBackground;
  final Color unreadSeparatorText;
  final Color unreadSeparatorArrow;

  /// Emoji keyboard (fromPalette → emojiKeyboard).
  final Color emojiBackground;
  final Color emojiIcon;
  final Color emojiIconSelected;
  final Color emojiTabIndicator;
  final Color emojiSectionTitle;
  final Color emojiSearchBackground;
  final Color emojiSearchIcon;
  final Color emojiSearchText;
  final Color emojiPopupBackground;
  final Color emojiSelector;

  final Color mediaTimeBackground;
  final Color mediaTimeText;

  final Color scrollToBottomBackground;
  final Color scrollToBottomIcon;

  final List<Color> avatarPalette;
  final List<Color> avatarPaletteEnd;

  const ChatColors({
    required this.accent,
    required this.onAccent,
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.separator,
    required this.incomingBubble,
    required this.incomingText,
    required this.incomingMeta,
    required this.outgoingBubble,
    required this.outgoingText,
    required this.outgoingMeta,
    required this.error,
    required this.online,
    required this.inputBackground,
    required this.inputText,
    required this.placeholder,
    required this.inputFieldBorder,
    required this.composerIcon,
    required this.dayPillBackground,
    required this.dayPillText,
    required this.ticksSent,
    required this.ticksRead,
    required this.incomingReplyLine,
    required this.outgoingReplyLine,
    required this.outgoingOverlay,
    required this.reactionBackground,
    required this.reactionActiveBackground,
    required this.incomingReaction,
    required this.incomingReactionText,
    required this.incomingReactionTextChosen,
    required this.outgoingReaction,
    required this.outgoingReactionText,
    required this.outgoingReactionTextChosen,
    required this.unreadSeparatorBackground,
    required this.unreadSeparatorText,
    required this.unreadSeparatorArrow,
    required this.emojiBackground,
    required this.emojiIcon,
    required this.emojiIconSelected,
    required this.emojiTabIndicator,
    required this.emojiSectionTitle,
    required this.emojiSearchBackground,
    required this.emojiSearchIcon,
    required this.emojiSearchText,
    required this.emojiPopupBackground,
    required this.emojiSelector,
    required this.mediaTimeBackground,
    required this.mediaTimeText,
    required this.scrollToBottomBackground,
    required this.scrollToBottomIcon,
    required this.avatarPalette,
    required this.avatarPaletteEnd,
  });

  static const Color _blue = Color(0xFF2B6FE6);

  /// plain / light (src/appearances/plain.ts → plainLight)
  static const light = ChatColors(
    accent: _blue,
    onAccent: Color(0xFFFFFFFF),
    background: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF0F2F5),
    text: Color(0xFF111418),
    textSecondary: Color(0xFF5F6671),
    textTertiary: Color(0xFF8E959F),
    separator: Color(0x14111418),
    // User request: sender (outgoing) = light, receiver (incoming) = blue.
    incomingBubble: _blue,
    incomingText: Color(0xFFFFFFFF),
    incomingMeta: Color(0xC7FFFFFF),
    outgoingBubble: Color(0xFFFFFFFF),
    outgoingText: Color(0xFF111418),
    outgoingMeta: Color(0xFF8E959F),
    error: Color(0xFFDC3545),
    online: Color(0xFF2E9E5B),
    inputBackground: Color(0xFFFFFFFF),
    inputText: Color(0xFF111418),
    placeholder: Color(0xFF8E959F),
    inputFieldBorder: Color(0x14111418),
    composerIcon: Color(0xFF8E959F),
    dayPillBackground: Color(0xFFF0F2F5),
    dayPillText: Color(0xFF5F6671),
    ticksSent: Color(0xFF8E959F),
    ticksRead: _blue,
    incomingReplyLine: Color(0xFFFFFFFF),
    outgoingReplyLine: _blue,
    outgoingOverlay: Color(0x1FFFFFFF),
    reactionBackground: Color(0xFFF0F2F5),
    reactionActiveBackground: Color(0x262B6FE6),
    incomingReaction: _blue,
    incomingReactionText: _blue,
    incomingReactionTextChosen: Color(0xFFFFFFFF),
    outgoingReaction: Color(0xFFFFFFFF),
    outgoingReactionText: _blue,
    outgoingReactionTextChosen: _blue,
    unreadSeparatorBackground: Color(0xEBFFFFFF),
    unreadSeparatorText: Color(0xFF5F6671),
    unreadSeparatorArrow: Color(0xFF8E959F),
    emojiBackground: Color(0xFFF0F2F5),
    emojiIcon: Color(0xFF8E959F),
    emojiIconSelected: Color(0xFF5F6671),
    emojiTabIndicator: Color(0x2E8E959F),
    emojiSectionTitle: Color(0xFF5F6671),
    emojiSearchBackground: Color(0xFFE4E7EC),
    emojiSearchIcon: Color(0xFF8E959F),
    emojiSearchText: Color(0xFF111418),
    emojiPopupBackground: Color(0xFFFFFFFF),
    emojiSelector: Color(0xFFE4E7EC),
    mediaTimeBackground: Color(0x66000000),
    mediaTimeText: Color(0xFFFFFFFF),
    scrollToBottomBackground: Color(0xFFFFFFFF),
    scrollToBottomIcon: Color(0xFF5F6671),
    avatarPalette: ChatPalette.day,
    avatarPaletteEnd: ChatPalette.dayEnd,
  );

  /// plain / dark (src/appearances/plain.ts → plainDark)
  static const dark = ChatColors(
    accent: Color(0xFF3B82F6),
    onAccent: Color(0xFFFFFFFF),
    background: Color(0xFF0F1115),
    surface: Color(0xFF1B1E24),
    surfaceAlt: Color(0xFF16191E),
    text: Color(0xFFF2F4F7),
    textSecondary: Color(0xFFA4ABB6),
    textTertiary: Color(0xFF6E7681),
    separator: Color(0x14FFFFFF),
    // User request: sender (outgoing) = light, receiver (incoming) = blue.
    incomingBubble: _blue,
    incomingText: Color(0xFFFFFFFF),
    incomingMeta: Color(0xB8FFFFFF),
    outgoingBubble: Color(0xFF22252B),
    outgoingText: Color(0xFFF2F4F7),
    outgoingMeta: Color(0xFF7D8590),
    error: Color(0xFFFF6369),
    online: Color(0xFF3DD68C),
    inputBackground: Color(0xFF1B1E24),
    inputText: Color(0xFFF2F4F7),
    placeholder: Color(0xFF6E7681),
    inputFieldBorder: Color(0x14FFFFFF),
    composerIcon: Color(0xFF6E7681),
    dayPillBackground: Color(0xFF16191E),
    dayPillText: Color(0xFFA4ABB6),
    ticksSent: Color(0xFF6E7681),
    ticksRead: Color(0xFF7DB0FF),
    incomingReplyLine: Color(0xFFFFFFFF),
    outgoingReplyLine: Color(0xFF7DB0FF),
    outgoingOverlay: Color(0x1FFFFFFF),
    reactionBackground: Color(0xFF16191E),
    reactionActiveBackground: Color(0x263B82F6),
    incomingReaction: Color(0xFF7DB0FF),
    incomingReactionText: Color(0xFF7DB0FF),
    incomingReactionTextChosen: Color(0xFF0F1115),
    outgoingReaction: Color(0xFFFFFFFF),
    outgoingReactionText: _blue,
    outgoingReactionTextChosen: _blue,
    unreadSeparatorBackground: Color(0xEB1B1E24),
    unreadSeparatorText: Color(0xFFA4ABB6),
    unreadSeparatorArrow: Color(0xFF6E7681),
    emojiBackground: Color(0xFF16191E),
    emojiIcon: Color(0xFF6E7681),
    emojiIconSelected: Color(0xFFA4ABB6),
    emojiTabIndicator: Color(0x2E6E7681),
    emojiSectionTitle: Color(0xFFA4ABB6),
    emojiSearchBackground: Color(0xFF232730),
    emojiSearchIcon: Color(0xFF6E7681),
    emojiSearchText: Color(0xFFF2F4F7),
    emojiPopupBackground: Color(0xFF1B1E24),
    emojiSelector: Color(0xFF232730),
    mediaTimeBackground: Color(0x66000000),
    mediaTimeText: Color(0xFFFFFFFF),
    scrollToBottomBackground: Color(0xFF1B1E24),
    scrollToBottomIcon: Color(0xFFA4ABB6),
    avatarPalette: ChatPalette.night,
    avatarPaletteEnd: ChatPalette.nightEnd,
  );
}

/// Avatar gradient palettes (src/appearances/shared.ts).
class ChatPalette {
  static const day = [
    Color(0xFFFF845E),
    Color(0xFFFEBB5B),
    Color(0xFFB694F9),
    Color(0xFF9AD164),
    Color(0xFF5BCBE3),
    Color(0xFF5CAFFA),
    Color(0xFFFF8AAC),
  ];
  static const dayEnd = [
    Color(0xFFD45246),
    Color(0xFFF68136),
    Color(0xFF6C61DF),
    Color(0xFF46BA43),
    Color(0xFF359AD4),
    Color(0xFF408ACF),
    Color(0xFFD95574),
  ];
  static const night = [
    Color(0xFFE86C6A),
    Color(0xFFF2BC64),
    Color(0xFFB694F9),
    Color(0xFF9AD164),
    Color(0xFF5BCBE3),
    Color(0xFF5CAFFA),
    Color(0xFFFF8AAC),
  ];
  static const nightEnd = [
    Color(0xFFE14747),
    Color(0xFFE58943),
    Color(0xFF6C61DF),
    Color(0xFF46BA43),
    Color(0xFF359AD4),
    Color(0xFF408ACF),
    Color(0xFFD95574),
  ];
}

/// Radii (sharedRadii) + spacing (sharedSpacing) + typography (sharedTypography).
class ChatMetrics {
  // list row (CHAT_LIST_ROW_HEIGHT)
  static const double rowHeight = 70;

  // radii
  static const double bubble = 17;
  static const double bubbleGrouped = 6;
  static const double inputField = 22;
  static const double sendButton = 22;
  static const double reaction = 13;
  static const double dayPill = 11;
  static const double media = 15;
  static const double mediaInner = 4;
  static const double mediaTimePill = 8;
  static const double replyQuote = 5;

  // spacing
  static const double bubblePaddingV = 5;
  static const double bubblePaddingBottom = 8.5;
  static const double bubblePaddingH = 9;
  static const double withinGroup = 2;
  static const double betweenGroups = 6;
  static const double screenEdge = 7;
  static const double inputToolbarPaddingV = 9;

  // composer / avatar / send
  static const double composerMinHeight = 44;
  static const double composerMaxHeight = 149;
  static const double composerFieldPaddingH = 12;
  static const double avatarSize = 42;
  static const double sendButtonSize = 44;

  // voice (sharedVoice)
  static const double cancelThreshold = 140;
  static const double lockThreshold = 57;

  // bubble behaviour (sharedBubble)
  static const double maxWidthInset = 80;
  static const int bigEmojiMaxCount = 20;

  // typography (px)
  static const double messageFont = 16;
  static const double messageLine = 19;
  static const double timeFont = 12;
  static const double timeLine = 14;
  static const double senderNameFont = 14;
  static const double dayFont = 14;
  static const double replyNameFont = 14;
  static const double replyTextFont = 14;
  static const double reactionCountFont = 12;
  static const double composerFont = 18;
  static const double composerLine = 21;

  // emoji keyboard (EmojiGrid/constants.ts)
  static const double emojiTabsHeight = 36;
  static const double emojiTabSize = 30;
  static const double emojiTabGap = 3;
  static const double emojiGridPaddingH = 5;
  static const double emojiGridPaddingBottom = 44;
  static const double emojiSearchRow = 50;
  static const double emojiSearchPill = 36;
  static const double emojiHeaderHeight = 27;
  static const double emojiBackspaceWidth = 56;
  static const double emojiBackspaceHeight = 48;
  static const int emojiColumns = 8;

  // unread separator (UnreadSeparator.tsx)
  static const double unreadCellHeight = 40;
  static const double unreadBarHeight = 27;
  static const double unreadBarTop = 7;

  // selection bar (SelectionBar.tsx)
  static const double selectionButtonWidth = 48;

  // typing indicator (TypingIndicator/styles.ts)
  static const double typingWidth = 45;
  static const double typingHeight = 35;
  static const double typingDot = 8;

  // reactions (MessageReactions.tsx)
  static const double reactionPillHeight = 26;
  static const double reactionEmojiBox = 20;
  static const double reactionGap = 4;
  static const double reactionPaddingH = 8;

  // empty chat (ChatEmpty.tsx)
  static const double emptyCardMax = 260;
  static const double emptySticker = 112;
}

/// Context se theme (light/dark) — widgets isi se colors lete hain.
ChatColors chatColorsOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? ChatColors.dark
    : ChatColors.light;
