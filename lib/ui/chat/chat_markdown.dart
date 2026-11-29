import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Markdown + link preview — `src/components/MarkdownMessageText.tsx` +
/// `LinkPreviewCard.tsx` se port (MIT).
///
/// Inline: **bold**, *italic* / _italic_, ~~strike~~, `code`, [text](url).
/// Block: # .. ###### heading, > quote, - / * bullet, 1. numbered, ``` code fence.
class ChatMarkdown extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color linkColor;
  final ValueChanged<String>? onTapLink;

  /// Code block ka background.
  final Color codeBackground;

  const ChatMarkdown({
    super.key,
    required this.text,
    required this.style,
    required this.linkColor,
    required this.codeBackground,
    this.onTapLink,
  });

  @override
  State<ChatMarkdown> createState() => _ChatMarkdownState();
}

class _ChatMarkdownState extends State<ChatMarkdown> {
  // Har rebuild par naye TapGestureRecognizer bante hain — inhe dispose karna
  // zaroori hai warna gesture arena mein leak hote hain.
  final List<TapGestureRecognizer> _recs = [];

  TextStyle get style => widget.style;
  Color get linkColor => widget.linkColor;
  Color get codeBackground => widget.codeBackground;
  void Function(String)? get onTapLink => widget.onTapLink;

  void _clearRecs() {
    for (final r in _recs) {
      r.dispose();
    }
    _recs.clear();
  }

  /// Recognizer banao + list mein rakho (rebuild/dispose par dispose ho jayega).
  TapGestureRecognizer _rec(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recs.add(r);
    return r;
  }

  @override
  void dispose() {
    _clearRecs();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecs();
    final blocks = _blocks(widget.text);
    if (blocks.length == 1 && blocks.first is _Inline) {
      return Text.rich((blocks.first as _Inline).span, style: style);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final b in blocks) _block(context, b),
      ],
    );
  }

  Widget _block(BuildContext context, _Block b) {
    if (b is _Inline) return Text.rich(b.span, style: style);
    if (b is _Heading) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(
          b.span,
          style: style.copyWith(
            fontSize: style.fontSize != null ? style.fontSize! * b.scale : null,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    if (b is _Quote) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: linkColor, width: 2)),
        ),
        child: Text.rich(b.span, style: style),
      );
    }
    if (b is _Bullet) {
      return Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(b.marker, style: style),
            const SizedBox(width: 4),
            Flexible(child: Text.rich(b.span, style: style)),
          ],
        ),
      );
    }
    if (b is _CodeBlock) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: codeBackground,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          b.code,
          style: style.copyWith(fontFamily: 'monospace', fontSize: 13),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  // ---- block splitter -------------------------------------------------

  List<_Block> _blocks(String src) {
    final out = <_Block>[];
    final lines = src.replaceAll('\r\n', '\n').split('\n');
    final buf = <String>[];

    void flush() {
      if (buf.isEmpty) return;
      final s = buf.join('\n');
      buf.clear();
      if (s.trim().isEmpty) return;
      out.add(_Inline(_inline(s)));
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        flush();
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        out.add(_CodeBlock(code.join('\n')));
        continue;
      }
      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
      if (h != null) {
        flush();
        out.add(_Heading(_inline(h.group(2)!), h.group(1)!.length));
        continue;
      }
      if (line.trimLeft().startsWith('> ')) {
        flush();
        out.add(_Quote(_inline(line.trimLeft().substring(2))));
        continue;
      }
      final bullet = RegExp(r'^\s*[-*•]\s+(.*)$').firstMatch(line);
      if (bullet != null) {
        flush();
        out.add(_Bullet('•', _inline(bullet.group(1)!)));
        continue;
      }
      final num = RegExp(r'^\s*(\d+)\.\s+(.*)$').firstMatch(line);
      if (num != null) {
        flush();
        out.add(_Bullet('${num.group(1)}.', _inline(num.group(2)!)));
        continue;
      }
      buf.add(line);
    }
    flush();
    return out;
  }

  // ---- inline parser --------------------------------------------------

  /// `[text](url)` → link, `**b**`, `*i*`/`_i_`, `~~s~~`, `` `c` ``.
  TextSpan _inline(String src) {
    final spans = <InlineSpan>[];
    var i = 0;
    final n = src.length;

    void push(String s, {bool bold = false, bool italic = false, bool strike = false, bool code = false, String? link}) {
      if (s.isEmpty) return;
      spans.add(
        TextSpan(
          text: s,
          style: TextStyle(
            fontWeight: bold
                ? FontWeight.w700
                : italic
                ? FontWeight.w300
                : null,
            decoration: strike
                ? TextDecoration.lineThrough
                : (link != null ? TextDecoration.underline : null),
            color: link != null ? linkColor : null,
            fontFamily: code ? 'monospace' : null,
            backgroundColor: code ? codeBackground : null,
          ),
          recognizer: link == null ? null : _rec(() => onTapLink?.call(link)),
        ),
      );
    }

    while (i < n) {
      // link [text](url)
      if (src[i] == '[') {
        final close = src.indexOf('](', i);
        if (close > i) {
          final end = src.indexOf(')', close + 2);
          if (end > close) {
            push(src.substring(i + 1, close), link: src.substring(close + 2, end));
            i = end + 1;
            continue;
          }
        }
      }
      // **bold**
      if (src.startsWith('**', i)) {
        final end = src.indexOf('**', i + 2);
        if (end > i + 2) {
          push(src.substring(i + 2, end), bold: true);
          i = end + 2;
          continue;
        }
      }
      // ~~strike~~
      if (src.startsWith('~~', i)) {
        final end = src.indexOf('~~', i + 2);
        if (end > i + 2) {
          push(src.substring(i + 2, end), strike: true);
          i = end + 2;
          continue;
        }
      }
      // `code`
      if (src[i] == '`') {
        final end = src.indexOf('`', i + 1);
        if (end > i + 1) {
          push(src.substring(i + 1, end), code: true);
          i = end + 1;
          continue;
        }
      }
      // *italic* / _italic_
      if (src[i] == '*' || src[i] == '_') {
        final ch = src[i];
        final end = src.indexOf(ch, i + 1);
        if (end > i + 1 && src[end - 1] != ' ') {
          push(src.substring(i + 1, end), italic: true);
          i = end + 1;
          continue;
        }
      }
      // plain run
      var j = i + 1;
      while (j < n && !src.startsWith('**', j) && !src.startsWith('~~', j)) {
        if (src[j] == '[' || src[j] == '`' || src[j] == '*' || src[j] == '_') break;
        j++;
      }
      push(src.substring(i, j));
      i = j;
    }
    return TextSpan(children: spans);
  }
}

/// Block types (inline / heading / quote / bullet / code fence).
class _Block {
  const _Block();
}

class _Inline extends _Block {
  final TextSpan span;
  const _Inline(this.span);
}

class _Heading extends _Block {
  final TextSpan span;
  final int level;
  const _Heading(this.span, this.level);
  double get scale {
    switch (level) {
      case 1:
        return 1.25;
      case 2:
        return 1.15;
      case 3:
        return 1.05;
      default:
        return 1;
    }
  }
}

class _Quote extends _Block {
  final TextSpan span;
  const _Quote(this.span);
}

class _Bullet extends _Block {
  final String marker;
  final TextSpan span;
  const _Bullet(this.marker, this.span);
}

class _CodeBlock extends _Block {
  final String code;
  const _CodeBlock(this.code);
}

/// Message mein URL ho to neeche chhota link card (LinkPreviewCard).
class ChatLinkPreview extends StatelessWidget {
  final String url;
  final Color background;
  final Color text;
  final Color secondary;
  final Color accent;
  final VoidCallback? onTap;

  const ChatLinkPreview({
    super.key,
    required this.url,
    required this.background,
    required this.text,
    required this.secondary,
    required this.accent,
    this.onTap,
  });

  String get _host {
    final m = RegExp(r'^[a-z]+://([^/]+)', caseSensitive: false).firstMatch(url);
    return m?.group(1) ?? url;
  }

  /// Sirf http/https kholo — markdown mein aaye `javascript:` / `file:` /
  /// `intent:` jaise scheme par kuch nahi chalta (launchUrl se pehle block).
  Future<void> _open() async {
    final u = Uri.tryParse(url);
    if (u == null) return;
    if (u.scheme != 'http' && u.scheme != 'https') return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap ?? _open,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_rounded, size: 16, color: accent),
            const SizedBox(width: 6),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: text,
                    ),
                  ),
                  Text(
                    url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}