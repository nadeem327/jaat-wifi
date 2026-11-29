#!/usr/bin/env python3
"""emojiData.ts (react-native-chat, MIT) -> Dart source.

Usage: python3 gen_emoji_data.py <emojiData.ts> <out.dart>
"""
import re
import sys

src = open(sys.argv[1], encoding="utf-8").read()

ROW = re.compile(
    r"\['([a-z_]+)',\s*'((?:[^'\\]|\\.)*)'\s*,\s*'((?:[^'\\]|\\.)*)'\s*\]"
)

LABELS = {
    "smileys": "Smileys",
    "animals": "Animals & Nature",
    "food": "Food & Drink",
    "activities": "Activities",
    "travel": "Travel & Places",
    "objects": "Objects",
    "symbols": "Symbols",
    "flags": "Flags",
}


def unescape(s: str) -> str:
    return s.replace("\\'", "'").replace("\\\\", "\\")


def dart_str(s: str) -> str:
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


rows = ROW.findall(src)
if not rows:
    sys.exit("no rows parsed")

out = []
a = out.append
a("// GENERATED FILE — react-native-chat (kesha-antonov) src/emoji/emojiData.ts se")
a("// (MIT). Haath se edit NAHI karna; dobara banane ke liye:")
a("//   python3 scripts/gen_emoji_data.py <rn-chat-src>/src/emoji/emojiData.ts \\")
a("//       lib/ui/chat/emoji_data.dart")
a("")
a("/// Ek tab: key, dikhne wala label, emoji list, aur har emoji ke search words.")
a("class ChatEmojiCategory {")
a("  final String key;")
a("  final String label;")
a("  final List<String> emojis;")
a("")
a("  /// Har entry usi index ke emoji ke search words ('|' se alag).")
a("  final List<String> keywords;")
a("")
a("  /// Source (rn-chat) mein skin-tone wale emoji ke aage `~` hota hai (jaise")
a("  /// `👍~`) — wo marker sirf data ka hai, message mein nahi jana chahiye.")
a("  /// Isliye yahan hi strip ho jata hai.")
a("  ChatEmojiCategory(")
a("    this.key,")
a("    this.label,")
a("    List<String> emojis,")
a("    this.keywords,")
a("  ) : emojis = List<String>.unmodifiable(")
a("        emojis.map(")
a("          (e) => e.endsWith('~') ? e.substring(0, e.length - 1) : e,")
a("        ),")
a("      );")
a("}")
a("")
a("/// Saare tabs (source ke EMOJI_DATA se, tarteeb wahi).")
a("final List<ChatEmojiCategory> kChatEmojiCategories = <ChatEmojiCategory>[")
for key, emo, words in rows:
    el = [unescape(e) for e in emo.split(" ") if e]
    wl = [unescape(w) for w in words.split(" ") if w]
    if len(wl) != len(el):
        wl = (wl + [""] * len(el))[: len(el)]
    a("  ChatEmojiCategory(")
    a(f"    {dart_str(key)},")
    a(f"    {dart_str(LABELS.get(key, key))},")
    a("    <String>[" + ", ".join(dart_str(e) for e in el) + "],")
    a("    <String>[" + ", ".join(dart_str(w) for w in wl) + "],")
    a("  ),")
a("];")
a("")

open(sys.argv[2], "w", encoding="utf-8").write("\n".join(out))
print(
    f"wrote {sys.argv[2]}: {len(rows)} tabs, "
    f"{sum(len(r[1].split()) for r in rows)} emojis"
)