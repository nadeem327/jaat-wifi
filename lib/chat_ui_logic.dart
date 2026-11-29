/// Pure UI logic for the chat screen. Kept separate from widgets so the
/// behaviour can be tested without pumping a Flutter tree.
library;

import 'dart:developer' as dev;
import 'dart:io';

/// Debug log — `developer.log` (debugPrint nahi), release build mein strip
/// nahi hota. Pehle bare `log(...)` calls the jo kahin define hi nahi the,
/// is liye CI ka compile step fail ho raha tha.
///
/// Alias (`as dev`) zaroori hai: plain `import 'dart:developer'` ke baad
/// `developer.log(...)` "Undefined name 'developer'" deta hai (isi SDK/Flutter
/// frontend par dono jagah reproduce hua).
void log(String msg) => dev.log(msg, name: 'jaat');

enum ChatScrollIntent { none, jumpToLatest, preserveAnchor }

/// Chat opens at the newest message, but scrolling up to load older history
/// must not yank the user back down. Initial jump and "new message arrived"
/// are separate intents from a history prepend.
ChatScrollIntent decideScrollIntent({
  required bool initialJumpDone,
  required bool appendedNewMessage,
  required bool prependedOlderMessage,
  required bool userNearBottom,
  required bool historyJustLoaded,
}) {
  if (!initialJumpDone) return ChatScrollIntent.jumpToLatest;
  if (prependedOlderMessage) return ChatScrollIntent.preserveAnchor;
  if (historyJustLoaded || appendedNewMessage) {
    return userNearBottom ? ChatScrollIntent.jumpToLatest : ChatScrollIntent.none;
  }
  return ChatScrollIntent.none;
}

bool sameCalendarDay(int aMs, int bMs) {
  final a = DateTime.fromMillisecondsSinceEpoch(aMs);
  final b = DateTime.fromMillisecondsSinceEpoch(bMs);
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Short alias used by the chat list divider.
bool isSameDay(DateTime a, DateTime b) =>
    sameCalendarDay(a.millisecondsSinceEpoch, b.millisecondsSinceEpoch);

/// Recording elapsed time that excludes paused intervals.
class VoiceElapsed {
  VoiceElapsed({required this.startMs});

  final int startMs;
  int _pausedTotalMs = 0;
  int? _pausedAtMs;

  bool get paused => _pausedAtMs != null;

  int elapsedMs(int nowMs) {
    final end = _pausedAtMs ?? nowMs;
    final raw = end - startMs - _pausedTotalMs;
    return raw < 0 ? 0 : raw;
  }

  void pause(int nowMs) {
    if (_pausedAtMs == null) _pausedAtMs = nowMs;
  }

  void resume(int nowMs) {
    final p = _pausedAtMs;
    if (p == null) return;
    if (nowMs > p) _pausedTotalMs += nowMs - p;
    _pausedAtMs = null;
  }
}

String formatVoiceTime(int elapsedMs) {
  final s = (elapsedMs / 1000).floor();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

// Source (react-native-chat): voice.lockThreshold=57, cancelThreshold=140
// (width*0.35 cap). Lock = up>=57 (dy<=-57), cancel = dx<=-140.
const double kLockThresholdDy = -57;
const double kCancelThresholdDx = -140;
// Hints dikhne se pehle, commit in thresholds par hota hai.
const double kLockHintThresholdDy = -30;
const double kCancelHintThresholdDx = -50;
const int kVoiceBubbleAnimMs = 300;
const double kVoiceBubbleHoldScale = 1.4;

/// Slide hints dikhane ke liye text. Lock (up) ko cancel (left) par priority.
String voiceHintText({required bool lock, required bool cancel}) {
  if (lock) return 'Slide up to lock';
  if (cancel) return 'Slide to delete';
  return '';
}

/// Bubble sirf hold (recording, unlocked) par bara hota hai.
/// Lock ho gaye ya chhod diye to 1.0 — locked mode me send/pause controls normal.
double voiceMicScale({required bool recording, required bool locked}) {
  if (!recording || locked) return 1.0;
  return kVoiceBubbleHoldScale;
}

class VoiceDragDecision {
  const VoiceDragDecision({required this.lock, required this.cancel});

  final bool lock;
  final bool cancel;
}

/// LOCK_BLOCK ka faisla: lock (upar slide) tabhi jab finger kaafi seedha ho,
/// yani left ki taraf drift kam ho. `progress` 1.0 = bilkul seedha, 0.0 = poora
/// left (cancel).
///
/// 0.7 = source (react-native-chat) ka default: 140dp mein se max 42dp left
/// drift allowed. Isse sakht karne (0.9+) par lock mushkil, dheela karne
/// (0.3) par galti se lock ho jata hai.
bool micLockAllowed(double progress) {
  return progress >= 0.7;
}

/// Source (useRecordGesture.ts) jaisa: dx ko -cancelThreshold se clamp karo,
/// progress = 1 - |dx|/cancelThreshold. progress<=0 = cancel. Lock = up>=lockThreshold.
VoiceDragDecision voiceDragDecision({required double dx, required double dy}) {
  final clamped = dx.clamp(-kCancelThresholdDx.abs(), 0.0);
  final progress = 1 - clamped.abs() / kCancelThresholdDx.abs();
  final up = (-dy).clamp(0.0, kLockThresholdDy.abs());
  final lock = up >= kLockThresholdDy.abs() && micLockAllowed(progress);
  return VoiceDragDecision(
    lock: lock,
    cancel: progress <= 0,
  );
}

/// Returns null when the tapped bubble is not the one currently loaded in the
/// shared player — scrubbing another bubble must not seek the active player.
int? voiceSeekMs({
  required bool isThis,
  required int durationMs,
  required double dx,
  required double width,
}) {
  if (!isThis || durationMs <= 0 || width <= 0) return null;
  final f = (dx / width).clamp(0.0, 1.0);
  return (durationMs * f).round();
}

Duration voiceDisplayDuration({
  required bool isThis,
  required Duration position,
  required Duration duration,
}) {
  return isThis ? position : duration;
}

Future<bool> deleteFileQuietly(String path) async {
  try {
    final f = File(path);
    if (!f.existsSync()) return false;
    await f.delete();
    return true;
  } catch (_) {
    return false;
  }
}

Map<String, dynamic> imageAttachmentContent({
  required String uri,
  required String name,
  required int bytes,
  required String mime,
}) {
  return <String, dynamic>{
    'msgtype': 'm.image',
    'body': name,
    'url': uri,
    'info': <String, dynamic>{
      'mimetype': mime,
      'size': bytes,
    },
  };
}

/// Video bubble ka content. `duration` optional hai — na ho to bubble sirf
/// player dikhata hai (crash nahi hota).
Map<String, dynamic> videoAttachmentContent({
  required String uri,
  required String name,
  required int bytes,
  required String mime,
  int? durationMs,
}) {
  return <String, dynamic>{
    'msgtype': 'm.video',
    'body': name,
    'url': uri,
    'info': <String, dynamic>{
      'mimetype': mime,
      'size': bytes,
      if (durationMs != null && durationMs > 0) 'duration': durationMs,
    },
  };
}

/// Document (pdf/zip/docx…) — bubble par naam dikhta hai, tap par download.
Map<String, dynamic> fileAttachmentContent({
  required String uri,
  required String name,
  required int bytes,
  required String mime,
}) {
  return <String, dynamic>{
    'msgtype': 'm.file',
    'body': name,
    'url': uri,
    'info': <String, dynamic>{
      'mimetype': mime,
      'size': bytes,
    },
  };
}

String mimeForAttachment(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.heic')) return 'image/heic';
  if (lower.endsWith('.mp4') || lower.endsWith('.m4v')) return 'video/mp4';
  if (lower.endsWith('.webm')) return 'video/webm';
  if (lower.endsWith('.mkv')) return 'video/x-matroska';
  if (lower.endsWith('.3gp')) return 'video/3gpp';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.zip')) return 'application/zip';
  if (lower.endsWith('.doc')) return 'application/msword';
  if (lower.endsWith('.docx')) {
    return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  }
  if (lower.endsWith('.xls')) return 'application/vnd.ms-excel';
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (lower.endsWith('.txt')) return 'text/plain';
  return 'application/octet-stream';
}

/// 49MB — Synapse default `max_upload_size` 50MB hai; thora margin taake
/// phone ki videos (aksar 40MB+) bhi chalein.
const int kMaxAttachmentBytes = 49 * 1024 * 1024;

/// Attach se pehle size check. `null` = theek hai, warna error message.
String? attachmentSizeError(int bytes) {
  if (bytes <= 0) return 'File khaali hai';
  if (bytes > kMaxAttachmentBytes) return 'File 49MB se bari hai';
  return null;
}

/// Kis message ka reply hai — Matrix event id + original ka sender/body.
class ReplyRef {
  const ReplyRef({required this.eventId, required this.sender, required this.body});

  final String eventId;
  final String sender;
  final String body;
}

/// Matrix `m.relates_to` — server par reply ka rishta yahin se banta hai.
Map<String, dynamic> replyRelatesTo(String eventId) =>
    <String, dynamic>{'rel_type': 'm.in_reply_to', 'event_id': eventId};

/// Spec ke mutabiq `body` mein quote prefix — jo client reply samajhta nahi
/// (ya notification preview) usko bhi context mil jata hai.
String replyBodyPrefix(ReplyRef r) {
  final quoted = r.body.replaceAll('\n', '\n> ');
  return '> <${r.sender}> $quoted\n\n';
}

/// Server event se reply ka reference nikalna (timeline parse ke liye).
ReplyRef? replyRefFromContent(Map<String, dynamic> content) {
  final rel = content['m.relates_to'];
  if (rel is! Map) return null;
  if (rel['rel_type'] != 'm.in_reply_to') return null;
  final eid = rel['event_id'];
  if (eid is! String || eid.isEmpty) return null;
  return ReplyRef(eventId: eid, sender: '', body: '');
}

/// Typing ka agla qadam. Policy yahan hai — network calls isi faisle se banti
/// hain (isliye ye function pure hai aur test ho sakta hai).
enum TypingAction {
  none, // kuch na karo
  start, // pehli baar typing ON bhejo
  keepAlive, // timeout (10s) se pehle dobara ON bhejo
  stop, // typing OFF bhejo
}

/// Faisla: kab typing shuru karni hai, kab dohrani hai, kab rokni hai.
///
/// - `text` — abhi input mein kya hai (khali = user ne mita diya)
/// - `nowMs` / `lastSentMs` — abhi / pichli baar kab bheja
/// - `active` — hamari typing abhi server par ON hai
/// - `idleMs` — pichle keystroke se kitni der guzri
TypingAction nextTypingAction({
  required String text,
  required int nowMs,
  required int lastSentMs,
  required bool active,
  required int idleMs,
}) {
  // 1) Input khali -> typing band (agar on hai).
  if (text.trim().isEmpty) {
    return active ? TypingAction.stop : TypingAction.none;
  }
  // 2) 4s se zyada khamoshi -> band (3s wala timer bhi yahi karta hai).
  if (idleMs > 4000) {
    return active ? TypingAction.stop : TypingAction.none;
  }
  // 3) Pehli baar -> ON.
  if (!active) return TypingAction.start;
  // 4) Server ka timeout 10s hai — har 4s dobara ON, taake dikhta rahe.
  if (nowMs - lastSentMs >= 4000) return TypingAction.keepAlive;
  return TypingAction.none;
}
