import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_theme.dart';
import 'emoji_data.dart';

/// Poora emoji keyboard — `src/emoji/*` se port (MIT).
///
/// Tab strip 36 tall (30x30 tabs, 3 gap, r8 indicator), search row 50 (36 pill,
/// radius 18), grid 8 columns (5 side padding, neeche 44 backspace bubble ke
/// liye), section header 27 bold 15. Backspace bubble 56x48, hold par repeat
/// (350ms delay, 60ms interval).
Future<String?> showChatEmojiKeyboard(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _EmojiSheet(),
  );
}

class _EmojiSheet extends StatefulWidget {
  const _EmojiSheet();

  @override
  State<_EmojiSheet> createState() => _EmojiSheetState();
}

class _EmojiSheetState extends State<_EmojiSheet> {
  static const _kRecentsKey = 'chat_emoji_recents';
  static const _recentTab = 'recent';

  /// Tab fallback icons (TAB_FALLBACK) — react-native-svg ke baghair yahi dikhte hain.
  static const Map<String, String> _tabIcon = {
    _recentTab: '🕘',
    'smileys': '😀',
    'animals': '🐱',
    'food': '🍎',
    'activities': '⚽',
    'travel': '🚗',
    'objects': '💡',
    'symbols': '❤️',
    'flags': '🏳️',
  };

  final _search = TextEditingController();
  List<String> _recents = [];
  String _tab = 'smileys';
  Timer? _repeat;

  @override
  void initState() {
    super.initState();
    _loadRecents();
  }

  @override
  void dispose() {
    _repeat?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadRecents() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getStringList(_kRecentsKey) ?? const [];
    if (!mounted || raw.isEmpty) return;
    setState(() => _recents = raw);
  }

  Future<void> _saveRecents() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kRecentsKey, _recents);
  }

  void _pick(String emoji) {
    setState(() {
      _recents = [emoji, ..._recents.where((e) => e != emoji)].take(24).toList();
    });
    _saveRecents();
    Navigator.of(context).pop(emoji);
  }

  void _backspace() {
    final text = _search.text;
    if (text.isEmpty) return;
    // Rune (code point) level par kaato — emoji ek se zyada UTF-16 unit leta hai.
    final runes = text.runes.toList();
    if (runes.isEmpty) return;
    runes.removeLast();
    // setState zaroori — warna results list (jo _search par depend karti hai)
    // purani hi rehti hai jab tak user khud type na kare.
    setState(() {
      _search.text = String.fromCharCodes(runes);
      _search.selection = TextSelection.collapsed(offset: _search.text.length);
    });
  }

  void _startRepeat() {
    _repeat?.cancel();
    _repeat = Timer(const Duration(milliseconds: 350), () {
      _backspace();
      _repeat = Timer.periodic(const Duration(milliseconds: 60), (_) => _backspace());
    });
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  List<ChatEmojiCategory> get _tabs => [
    if (_recents.isNotEmpty)
      ChatEmojiCategory(_recentTab, 'Recent', [], []),
    ...kChatEmojiCategories,
  ];

  /// Search ho to sab tabs se match; warna chuna hua tab.
  List<String> get _shown {
    final q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      final out = <String>[];
      for (final cat in kChatEmojiCategories) {
        for (var i = 0; i < cat.emojis.length; i++) {
          if (i >= cat.keywords.length) continue;
          final kw = cat.keywords[i].toLowerCase();
          if (kw.contains(q)) out.add(cat.emojis[i]);
        }
      }
      return out;
    }
    if (_tab == _recentTab) return _recents;
    for (final cat in kChatEmojiCategories) {
      if (cat.key == _tab) return cat.emojis;
    }
    return const [];
  }

  String get _header {
    final q = _search.text.trim();
    if (q.isNotEmpty) return 'Results';
    if (_tab == _recentTab) return 'Recent';
    for (final cat in kChatEmojiCategories) {
      if (cat.key == _tab) return cat.label;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    final height = MediaQuery.of(context).size.height * 0.72;
    final shown = _shown;
    final tabs = _tabs;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: c.emojiBackground,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            // search row (50)
            SizedBox(
              height: ChatMetrics.emojiSearchRow,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: ChatMetrics.emojiSearchPill,
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(
                          color: c.emojiSearchBackground,
                          borderRadius: BorderRadius.circular(
                            ChatMetrics.emojiSearchPill / 2,
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: ChatMetrics.emojiSearchPill,
                              height: ChatMetrics.emojiSearchPill,
                              child: Icon(
                                Icons.search_rounded,
                                size: 16,
                                color: c.emojiSearchIcon,
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                controller: _search,
                                style: TextStyle(
                                  fontSize: 16,
                                  color: c.emojiSearchText,
                                ),
                                decoration: InputDecoration(
                                  isCollapsed: true,
                                  hintText: 'Search emoji',
                                  hintStyle: TextStyle(
                                    fontSize: 16,
                                    color: c.emojiSearchIcon,
                                  ),
                                  border: InputBorder.none,
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // backspace bubble (56x48)
                    GestureDetector(
                      onLongPressStart: (_) => _startRepeat(),
                      onLongPressEnd: (_) => _stopRepeat(),
                      onTap: _backspace,
                      child: Container(
                        width: ChatMetrics.emojiBackspaceWidth,
                        height: ChatMetrics.emojiBackspaceHeight,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.backspace_outlined,
                          size: 22,
                          color: c.emojiIcon,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // tab strip (36)
            SizedBox(
              height: ChatMetrics.emojiTabsHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final t in tabs)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: _TabButton(
                        icon: _tabIcon[t.key] ?? '😀',
                        selected: t.key == _tab && _search.text.isEmpty,
                        colors: c,
                        onTap: () => setState(() {
                          _tab = t.key;
                          _search.clear();
                        }),
                      ),
                    ),
                ],
              ),
            ),
            // section header (27)
            SizedBox(
              height: ChatMetrics.emojiHeaderHeight,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    _header,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.emojiSectionTitle,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? SizedBox(
                      height: 80,
                      child: Center(
                        child: Text(
                          'Koi emoji nahi mila',
                          style: TextStyle(
                            fontSize: 15,
                            color: c.emojiSectionTitle,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.only(
                        left: ChatMetrics.emojiGridPaddingH,
                        right: ChatMetrics.emojiGridPaddingH,
                        bottom: ChatMetrics.emojiGridPaddingBottom,
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: ChatMetrics.emojiColumns,
                            childAspectRatio: 1,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () => _pick(shown[i]),
                        borderRadius: BorderRadius.circular(4),
                        child: Center(
                          child: Text(
                            shown[i],
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String icon;
  final bool selected;
  final ChatColors colors;
  final VoidCallback onTap;
  const _TabButton({
    required this.icon,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: ChatMetrics.emojiTabSize,
        height: ChatMetrics.emojiTabSize,
        alignment: Alignment.center,
        decoration: selected
            ? BoxDecoration(
                color: colors.emojiTabIndicator,
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: Opacity(
          opacity: selected ? 1 : 0.45,
          child: Text(icon, style: const TextStyle(fontSize: 18)),
        ),
      ),
    );
  }
}