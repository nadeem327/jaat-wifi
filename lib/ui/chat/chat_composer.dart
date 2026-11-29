import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chat_theme.dart';
import '../../chat_ui_logic.dart';

/// Composer / InputToolbar — `src/InputToolbar/*` se port (MIT).
///
/// Island: 44 (radius 22) capsule jo 6 lines (149) tak barhti hai — emoji 44 cell,
/// text 18/21, attach 44; send/record circle 44 iske bahar dayen (gap 6).
/// Record: left 140dp (35% width cap) = cancel, up 57dp = lock.
class ChatComposer extends StatefulWidget {
  final bool recording;
  final int recordSeconds;

  /// Parent (chat_screen) ka slide decision — recording ke dauraan indicator
  /// yahi se aate hain. Pehle composer ka apna local `_locked`/`_cancel` sirf
  /// idle phase mein set hota tha, isliye recording shuru hote hi lock/cancel
  /// ka koi asar nahi dikhta tha (asli bug).
  final bool locked;
  final bool cancel;

  /// 0..1 (mic amplitude) — waveform isi se banti hai.
  final double amplitude;
  final String? replyName;
  final String? replyText;
  final bool editing;
  final VoidCallback? onCancelReply;
  final ValueChanged<String> onSend;
  final VoidCallback onRecordStart;
  final VoidCallback onRecordStop;
  final VoidCallback onRecordCancel;

  /// Recording ke dauraan mic par slide (lock/cancel) — parent inhe handle
  /// karta hai (chat_screen `_micLongPressMove`/`_micLongPressEnd`).
  final ValueChanged<Offset>? onRecordMove;
  final VoidCallback? onRecordEnd;
  final VoidCallback onEmoji;
  final VoidCallback onAttach;

  /// Parent ka controller/focus (chat_screen ke `_input` / `_focus`).
  /// Na do to apna internal ban jata hai.
  final TextEditingController? controller;
  final FocusNode? focusNode;

  const ChatComposer({
    super.key,
    required this.recording,
    this.recordSeconds = 0,
    this.locked = false,
    this.cancel = false,
    this.amplitude = 0,
    this.replyName,
    this.replyText,
    this.editing = false,
    this.onCancelReply,
    required this.onSend,
    required this.onRecordStart,
    required this.onRecordStop,
    required this.onRecordCancel,
    this.onRecordMove,
    this.onRecordEnd,
    required this.onEmoji,
    required this.onAttach,
    this.controller,
    this.focusNode,
  });

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _ctrl = TextEditingController();

  // Parent ne apna controller diya to wahi (dispose kaam NAHI), warna apna.
  TextEditingController get _tc => widget.controller ?? _ctrl;
  FocusNode? get _fn => widget.focusNode;

  // record gesture (local, sirf is widget ko rebuild karta hai)
  double _dx = 0;
  double _dy = 0;
  bool _locked = false;
  bool _cancel = false;

  /// Recording ke dauraan parent ka faisla (single source of truth), warna
  /// local (idle hold phase).
  bool get _effLocked => widget.recording ? widget.locked : _locked;
  bool get _effCancel => widget.recording ? widget.cancel : _cancel;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 140dp, lekin width ka 35% se zyada nahi (sharedVoice).
  double get _cancelAt => math.min(
    ChatMetrics.cancelThreshold,
    MediaQuery.of(context).size.width * 0.35,
  );

  String get _clock {
    final s = widget.recordSeconds;
    final m = s ~/ 60;
    return '$m:${(s % 60).toString().padLeft(2, '0')}';
  }

  void _send() {
    final t = _tc.text.trim();
    if (t.isEmpty) return;
    widget.onSend(t);
    _tc.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = chatColorsOf(context);
    final hasText = _tc.text.trim().isNotEmpty;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      color: c.inputBackground,
      padding: EdgeInsets.only(
        left: ChatMetrics.screenEdge,
        right: ChatMetrics.screenEdge,
        top: 4,
        bottom: ChatMetrics.inputToolbarPaddingV + bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.replyName != null || widget.replyText != null)
            _replyBanner(c),
          // Mic hold par hint (source: InputToolbar ka hint line) — recording
          // shuru hote hi dikhta hai, is liye "slide up to lock" pehli baar
          // press par hi nazar aata hai (pehle yeh hint sirf dead _micVisual
          // mein tha, composer tak kabhi nahi pahuncha).
          if (widget.recording) _hint(c),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: widget.recording ? _recBar(c) : _fieldGroup(c, hasText),
              ),
              const SizedBox(width: 6),
              _right(c, hasText),
            ],
          ),
        ],
      ),
    );
  }

  /// Island: [emoji 44][text][attach 44] — radius 22, 44→149.
  Widget _fieldGroup(ChatColors c, bool hasText) => Container(
    constraints: const BoxConstraints(
      minHeight: ChatMetrics.composerMinHeight,
      maxHeight: ChatMetrics.composerMaxHeight,
    ),
    decoration: BoxDecoration(
      color: c.surface,
      borderRadius: BorderRadius.circular(ChatMetrics.inputField),
      border: Border.all(color: c.inputFieldBorder, width: 0.5),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _cell(c, Icons.emoji_emotions_outlined, widget.onEmoji, tip: 'Emoji'),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ChatMetrics.composerFieldPaddingH,
            ),
            child: TextField(
              controller: _tc,
              focusNode: _fn,
              minLines: 1,
              maxLines: 6,
              keyboardType: TextInputType.multiline,
              style: TextStyle(
                fontSize: ChatMetrics.composerFont,
                height: ChatMetrics.composerLine / ChatMetrics.composerFont,
                color: c.inputText,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                hintText: 'Message',
                hintStyle: TextStyle(
                  fontSize: ChatMetrics.composerFont,
                  color: c.placeholder,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        _cell(c, Icons.attach_file_rounded, widget.onAttach, tip: 'Attach'),
      ],
    ),
  );

  /// 44 ka inset cell (emoji / attach).
  Widget _cell(
    ChatColors c,
    IconData icon,
    VoidCallback onTap, {
    String tip = '',
  }) => SizedBox(
    width: 44,
    height: ChatMetrics.composerMinHeight,
    child: IconButton(
      onPressed: onTap,
      tooltip: tip,
      icon: Icon(icon, size: 26, color: c.composerIcon),
    ),
  );

  /// Dayen cell: text ho to send, warna mic (hold = record).
  ///
  /// Yahan EK hi GestureDetector rehta hai (idle + recording dono) - kyunki
  /// recording shuru hote hi widget tree badal jata hai; agar naya gesture
  /// aaye to finger ke neeche `onLongPressStart` fire nahi hota aur move/end
  /// dead ho jate hain. Isliye start par recording shuru karte hain, move par
  /// locked/cancel (recording ke dauraan bhi), end par send/cancel.
  Widget _right(ChatColors c, bool hasText) {
    if (hasText && !widget.recording)
      return _sendBtn(c, Icons.send_rounded, _send);
    return GestureDetector(
      onLongPressStart: (_) {
        log('[MIC] gesture start recording=${widget.recording}');
        _dx = 0;
        _dy = 0;
        _locked = false;
        _cancel = false;
        if (!widget.recording) widget.onRecordStart();
      },
      onLongPressMoveUpdate: (d) {
        log(
          '[MIC] move dx=${d.offsetFromOrigin.dx.toStringAsFixed(1)} '
          'dy=${d.offsetFromOrigin.dy.toStringAsFixed(1)} '
          'recording=${widget.recording}',
        );
        _dx = d.offsetFromOrigin.dx;
        _dy = d.offsetFromOrigin.dy;
        if (widget.recording) {
          // Recording ke dauraan faisla parent ka hai (voiceDragDecision) —
          // wahi locked/cancel props se wapas aata hai aur _recBar repaint hota
          // hai. Yahan dobara math karne se do source ban jate the (ek "locked"
          // dikhata, doosra unlocked rakhta).
          widget.onRecordMove?.call(d.offsetFromOrigin);
        } else {
          setState(() {
            if (_dy < -ChatMetrics.lockThreshold) _locked = true;
            if (_locked) {
              _cancel = false;
            } else {
              _cancel = _dx < -_cancelAt;
            }
          });
        }
      },
      onLongPressEnd: (_) {
        log(
          '[MIC] gesture end recording=${widget.recording} '
          'locked=$_locked cancel=$_cancel',
        );
        if (widget.recording) {
          widget.onRecordEnd?.call();
          return;
        }
        final c2 = _cancel;
        _dx = 0;
        _dy = 0;
        _locked = false;
        _cancel = false;
        if (c2) {
          widget.onRecordCancel();
        } else {
          widget.onRecordStop();
        }
      },
      onTap: () => log('[MIC] tap recording=${widget.recording}'),
      child: _sendBtn(c, Icons.mic_rounded, null),
    );
  }

  /// 44 ka circle (radius 22) — send / record.
  ///
  /// `onTap == null` (mic hold): `IconButton` use NAHI karte — disabled
  /// `IconButton` pointer events khud claim kar leta hai, is liye parent
  /// `GestureDetector` ko long-press / slide-up / slide-left kabhi nahi milte.
  /// Sirf `Icon` (non-interactive) dikhate hain, gesture parent tak pahunchta hai.
  Widget _sendBtn(ChatColors c, IconData icon, VoidCallback? onTap) =>
      Container(
        width: ChatMetrics.sendButtonSize,
        height: ChatMetrics.sendButtonSize,
        decoration: BoxDecoration(
          color: c.accent,
          borderRadius: BorderRadius.circular(ChatMetrics.sendButton),
        ),
        child: onTap == null
            ? Icon(icon, size: 22, color: c.onAccent)
            : IconButton(
                onPressed: onTap,
                icon: Icon(icon, size: 22, color: c.onAccent),
              ),
      );

  /// Hint line (mic hold) — default "Slide up to lock · Slide left to cancel",
  /// cancel par source ka "Slide to delete", lock par "Locked".
  Widget _hint(ChatColors c) {
    final locked = _effLocked;
    final cancel = _effCancel;
    final hint = locked
        ? 'Locked'
        : (cancel
              ? voiceHintText(lock: false, cancel: true)
              : 'Slide up to lock · Slide left to cancel');
    final color = cancel ? c.error : (locked ? c.accent : c.composerIcon);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: Text(
          hint,
          key: ValueKey(hint),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }

  /// Recording bar (island ki jagah) — timer + waveform + trash/lock/cancel.
  ///
  /// Three states, WhatsApp jaisa:
  ///  - normal: left arrow (decorative), open lock
  ///  - `_effCancel` (finger slide-left): red "Cancel" indicator
  ///  - `_effLocked` (finger slide-up): red trash button (tap = cancel) + lock
  Widget _recBar(ChatColors c) {
    final locked = _effLocked;
    final cancel = _effCancel;
    return Container(
      height: ChatMetrics.composerMinHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: ChatMetrics.composerFieldPaddingH,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ChatMetrics.inputField),
        border: Border.all(color: c.inputFieldBorder, width: 0.5),
      ),
      child: Row(
        children: [
          if (locked)
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                onPressed: widget.onRecordCancel,
                icon: Icon(Icons.delete_outline_rounded, color: c.error),
              ),
            )
          else if (cancel)
            // Slide-left cancel feedback: red pill.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: c.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.close_rounded, size: 16, color: c.error),
                  const SizedBox(width: 4),
                  Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.error,
                    ),
                  ),
                ],
              ),
            )
          else
            Icon(Icons.keyboard_arrow_left_rounded, color: c.composerIcon),
          Text(
            _clock,
            style: TextStyle(
              fontSize: 15,
              color: cancel ? c.error : c.inputText,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: _wave(c)),
          const SizedBox(width: 6),
          Icon(
            locked ? Icons.lock_rounded : Icons.lock_open_rounded,
            size: 18,
            color: locked ? c.accent : c.composerIcon,
          ),
        ],
      ),
    );
  }

  /// Amplitude se waveform (source: recordingMeter) — 32 bars.
  Widget _wave(ChatColors c) => SizedBox(
    height: 24,
    child: CustomPaint(
      painter: _WavePainter(widget.amplitude, _effCancel ? c.error : c.accent),
    ),
  );

  /// Reply / edit banner island ke upar.
  Widget _replyBanner(ChatColors c) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.only(left: 9, right: 4, top: 6, bottom: 6),
    decoration: BoxDecoration(
      color: c.surfaceAlt,
      borderRadius: BorderRadius.circular(ChatMetrics.inputField),
    ),
    child: Row(
      children: [
        Container(
          width: 3,
          height: 34,
          decoration: BoxDecoration(
            color: c.accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.editing ? 'Edit message' : (widget.replyName ?? 'Reply'),
                style: TextStyle(
                  fontSize: ChatMetrics.replyNameFont,
                  fontWeight: FontWeight.w500,
                  color: c.accent,
                ),
              ),
              if (widget.replyText != null)
                Text(
                  widget.replyText!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: ChatMetrics.replyTextFont,
                    color: c.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          onPressed: widget.onCancelReply,
          icon: Icon(Icons.close_rounded, size: 20, color: c.composerIcon),
        ),
      ],
    ),
  );
}

/// 32 bars, amplitude (0..1) se height — pause par bhi aakhri shape rehti hai.
class _WavePainter extends CustomPainter {
  final double amplitude;
  final Color color;
  const _WavePainter(this.amplitude, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const n = 32;
    final w = 2.5;
    final gap = (size.width - n * w) / (n - 1);
    final paint = Paint()
      ..color = color
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    final t = DateTime.now().millisecondsSinceEpoch / 90;
    for (var i = 0; i < n; i++) {
      // beech ke bars lambe (envelope), amplitude se scale.
      final env = math.sin((i + 1) / (n + 1) * math.pi);
      final wob = 0.55 + 0.45 * math.sin(t + i * 0.7);
      final h = math.max(
        3.0,
        size.height * env * (0.25 + 0.75 * amplitude) * wob,
      );
      final x = i * (w + gap) + w / 2;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.amplitude != amplitude || old.color != color;
}
