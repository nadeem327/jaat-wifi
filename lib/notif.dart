import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'app_config.dart';

// ---- Quick-reply DIAGNOSTICS (/qrlog) ----
// Quick reply bg isolate mein kyun fail hota hai — asli wajah jaan-ne ke liye
// har step server ke /qrlog endpoint par log hota hai. `m` URL-encoded string.
// ⚠️ Yahan SIRF step/length log karo — message ka text, homeserver, roomId ya
// token kabhi nahi (plain HTTP par jata hai, server log mein reh jata hai).
const String _kQrLogUrl = '${AppConfig.server}/qrlog';
void _qrLog(String m) {
  try {
    unawaited(http.get(Uri.parse('$_kQrLogUrl?m=${Uri.encodeComponent(m)}'))
        .timeout(const Duration(seconds: 5)).catchError((_) {}));
  } catch (_) {}
}

/// Diagnostics (server /qrlog) — sync_service jaise doosre files bhi likh sakein.
void qrLog(String m) => _qrLog(m);

// ---- Admin reply notification (flutter_local_notifications) ----
// Jab SyncService naya admin message detect karta hai (aur chat khuli nahi),
// yeh alerting notification aati hai. Main isolate mein chalta hai.
final FlutterLocalNotificationsPlugin _n = FlutterLocalNotificationsPlugin();

/// bg isolate (FGS) mein native `jaat_chat` channel NAHI hota — plugin sirf
/// main engine (MainActivity.configureFlutterEngine) par register hota hai.
/// Isliye bg se native call skip (warna har 15s MissingPluginException ka spam).
bool _inBgIsolate = false;

Future<void> initNotifs() async {
  const a = AndroidInitializationSettings('@drawable/ic_stat_admin');
  const i = DarwinInitializationSettings();
  await _n.initialize(const InitializationSettings(android: a, iOS: i),
      onDidReceiveNotificationResponse: _onNotifResponse,
      onDidReceiveBackgroundNotificationResponse: _onBgNotifResponse);
  await _n
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

/// Admin aur friend dono ke liye common path.
/// `roomId` khali ho to native quick-reply session ke admin room par jayega
/// (purana behavior). Friend notification me roomId bheja jata hai taake reply
/// usi friend room me jaye, admin room me nahi.
Future<void> showChatReply(
  String body, {
  required String title,
  String roomId = '',
  int requestCode = 1001,
}) async {
  String session = '';
  try {
    final sp = await SharedPreferences.getInstance();
    session = sp.getString('mx_session_v2') ?? '';
  } catch (_) {}
  if (!_inBgIsolate) {
    try {
      await const MethodChannel('jaat_chat').invokeMethod('showReplyNotif', {
        'body': body,
        'session': session,
        'requestCode': requestCode,
        'title': title,
        'roomId': roomId,
      });
      return;
    } catch (e) {
      _qrLog('native notif FAIL: $e — fln fallback');
    }
  }
  try {
    const d = AndroidNotificationDetails(
      'jaat_chat',
      'JAAT Chat',
      channelDescription: 'JAAT WiFi — chat reply notifications',
      importance: Importance.high,
      priority: Priority.high,
      actions: [
        AndroidNotificationAction('quick_reply', 'Reply',
            showsUserInterface: false,
            inputs: [AndroidNotificationActionInput(label: 'Quick reply...')]),
      ],
    );
    await _n.show(requestCode, title, body,
        const NotificationDetails(android: d), payload: session);
  } catch (e) {
    _qrLog('fln fallback also FAIL: $e');
  }
}

/// WhatsApp jaisa: har chat ka apna STABLE notification id — us chat ka naya
/// message aaye to wahi notification update hoti hai (nayi nahi banti).
/// Admin = 1001, friend = 2000 + roomId hash.
int notifIdForRoom(String roomId) {
  if (roomId.isEmpty) return 1001;
  final h = roomId.hashCode & 0x7fffffff;
  return 2000 + (h % 8000);
}

Future<void> showAdminReply(String body) => showChatReply(
      body,
      title: 'JAAT WiFi — Admin',
      requestCode: 1001,
    );

/// Chat khul jaye to us chat ki notification hata do (WhatsApp jaisa).
Future<void> cancelRoomNotif(String roomId) async {
  final id = notifIdForRoom(roomId);
  try {
    await _n.cancel(id);
  } catch (_) {}
}

/// Admin chat khul jaye to admin notification hata do.
Future<void> cancelAdminNotif() => cancelRoomNotif('');

Future<void> showFriendReply(
  String body,
  String friendName,
  String roomId,
) =>
    showChatReply(
      body,
      title: friendName.trim().isEmpty ? 'JAAT WiFi — Dost' : friendName.trim(),
      roomId: roomId,
      requestCode: notifIdForRoom(roomId),
    );

bool _lastConnected = true;
void Function(String)? _quickReplyHandler;

/// Quick-reply handler register karo (main.dart se SyncService.sendText par).
void setQuickReplyHandler(void Function(String) fn) => _quickReplyHandler = fn;

void _onNotifResponse(NotificationResponse resp) {
  _qrLog('FG callback action=${resp.actionId}');
  if (resp.actionId == 'quick_reply') {
    final text = resp.input;
    _qrLog('FG inputLen=${text?.length ?? 0} payloadLen=${(resp.payload ?? '').length} '
        'handler=${_quickReplyHandler != null}');
    if (text != null && text.isNotEmpty && _quickReplyHandler != null) {
      // Foreground: chat-sync path (message local chat mein bhi aata hai).
      _quickReplyHandler!(text);
    } else if (text != null && text.isNotEmpty) {
      // Handler set nahi — payload se direct Matrix send.
      unawaited(_sendQuickReplyBg(text, resp.payload));
    } else {
      _qrLog('FG text empty — kuch nahi bheja');
    }
  }
  // Reply complete hone ke baad notification cancel — inline-reply spinner bhi
  // yahin hat-ta hai (v17 mein complete() API nahi, isliye cancel()).
  _cancelNotif('FG', resp.id);
}

/// `id` = wahi notification id jo dikhayi gayi thi (showChatReply ka
/// requestCode). Pehle hamesha 1 cancel hota tha, is liye asli notification
/// tray mein reh jati thi.
void _cancelNotif(String who, [int? id]) {
  // Bg isolate mein `_n` initialize nahi hota — cancel() future FAIL ho sakta hai,
  // jo unhandled async error ban kar isolate gira sakta hai. Isliye catchError.
  try {
    unawaited(_n.cancel(id ?? 1).catchError((_) {
      _qrLog('$who cancel future error');
    }));
  } catch (_) {
    _qrLog('$who cancel sync error');
  }
}

// Background isolate (app background/terminated) mein quick reply — direct Matrix
// send. Foreground callback tab use hota hai jab app foreground ho; background
// mein plugin response isi callback ko deta hai (showsUserInterface:false).
@pragma('vm:entry-point')
void _onBgNotifResponse(NotificationResponse resp) {
  _qrLog('BG callback action=${resp.actionId}');
  if (resp.actionId == 'quick_reply') {
    final text = resp.input;
    _qrLog('BG inputLen=${text?.length ?? 0} payloadLen=${(resp.payload ?? '').length}');
    if (text != null && text.isNotEmpty) {
      unawaited(_sendQuickReplyBg(text, resp.payload));
    } else {
      _qrLog('BG text empty — kuch nahi bheja');
    }
  }
  _cancelNotif('BG', resp.id);
}

Future<void> _sendQuickReplyBg(String text, [String? payload]) async {
  try {
    Map<String, dynamic> j;
    if (payload != null && payload.isNotEmpty) {
      // Notification payload mein session hai (showAdminReply) — bg isolate mein
      // SharedPreferences plugin reliable nahi, isliye yehi asli path.
      try {
        j = jsonDecode(payload) as Map<String, dynamic>;
      } catch (e) {
        _qrLog('payload decode fail: $e');
        return;
      }
    } else {
      _qrLog('payload EMPTY — SharedPreferences fallback');
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('mx_session_v2');
      if (raw == null || raw.isEmpty) {
        _qrLog('SP session null/empty — return');
        return;
      }
      j = jsonDecode(raw) as Map<String, dynamic>;
    }
    var hs = (j['homeserver'] ?? j['hs'] ?? '') as String;
    while (hs.endsWith('/')) hs = hs.substring(0, hs.length - 1);
    final token = (j['access_token'] ?? j['token'] ?? '') as String;
    final roomId = (j['room_id'] ?? j['roomId'] ?? '') as String;
    _qrLog('hsLen=${hs.length} tokenLen=${token.length} roomIdLen=${roomId.length}');
    if (hs.isEmpty || token.isEmpty || roomId.isEmpty) {
      _qrLog('hs/token/roomId missing — return');
      return;
    }
    final txn = 'qr${DateTime.now().millisecondsSinceEpoch}';
    final uri = Uri.parse('$hs/_matrix/client/v3/rooms/'
        '${Uri.encodeComponent(roomId)}/send/m.room.message/$txn');
    _qrLog('PUT send bodyLen=${text.length}');
    final r = await http.put(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'msgtype': 'm.text', 'body': text}),
    ).timeout(const Duration(seconds: 20));
    // 401/403/429/5xx par chup-chaap "sent" dikhana band — status alag log karo
    // taake /qrlog se pata chale ke reply asli mein gaya ya nahi.
    _qrLog(r.statusCode >= 200 && r.statusCode < 300
        ? 'PUT status=${r.statusCode} OK'
        : 'PUT status=${r.statusCode} FAIL');
  } catch (e) {
    _qrLog('PUT error: $e');
  }
}

// Foreground notification connected/disconnected + icon (sirf change par update).
Future<void> updateFgStatus(bool connected) async {
  if (connected == _lastConnected) return;
  _lastConnected = connected;
  try {
    await FlutterForegroundTask.updateService(
      notificationTitle: 'JAAT WiFi',
      notificationText: connected ? 'JAAT WiFi connected' : 'JAAT WiFi disconnected',
      notificationIcon:
          NotificationIcon(metaDataName: connected ? 'ic_stat_wifi' : 'ic_stat_wifi_off'),
    );
  } catch (_) {}
}

// ---- Background notifier (app kill hone par bhi notification) ----
// Main isolate (SyncService) activity destroy hone par mar jata hai -> sync
// ruk jata hai -> notification nahi aati. FGS ka bg isolate zinda rehta hai
// (onTaskRemoved -> RestartReceiver 1s + START_STICKY), isliye notif yahan
// chalti hai. Coordination:
//   - main isolate har active sync par markMainHeartbeat() likhta hai.
//   - bg loop heartbeat fresh ho to skip (main handle karta hai); stale ho
//     to room ke aakhri admin message se notif.
//   - dono isi last-admin-event watermark (markLastSeen) ko aage badhate hain
//     -> ek hi message par do notif kabhi nahi.
const String _kHeartbeat = 'bg_main_heartbeat_ts';
const String _kLastSeen = 'bg_last_admin_event_seen';
// Kis event ka notification ho chuka — app restart ke baad bhi yaad rehta hai
// (warna ek hi purane message ki notification baar baar aati thi).
const String _kNotifiedIds = 'bg_notified_ids';
final Set<String> _notifiedIds = {};
String _lastSeenCache = '';

/// Disk (SharedPreferences) + cache se notified IDs ka set — reload ke baad
/// bg isolate ko bhi main ke likhe IDs nazar aa jate hain.
Set<String> _notifiedFrom(SharedPreferences sp) {
  final out = <String>{..._notifiedIds};
  try {
    final raw = sp.getString(_kNotifiedIds);
    if (raw != null && raw.isNotEmpty) {
      final j = jsonDecode(raw);
      if (j is List) {
        for (final e in j) {
          out.add(e.toString());
        }
      }
    }
  } catch (_) {}
  final ls = sp.getString(_kLastSeen) ?? '';
  if (ls.isNotEmpty) out.add(ls);
  return out;
}

/// 120 se zyada purane IDs rakho mat (SharedPreferences chhota rahe).
/// ⚠️ HAMESHA naya Set return karo — pehle `s` (same object) wapas hota tha aur
/// caller `x..clear()..addAll(keep)` usi ko khaali kar deta tha (set hamesha
/// khaali -> har 15s wahi notification dobara).
Set<String> _capNotified(Set<String> s) {
  if (s.length <= 120) return <String>{...s};
  final keep = s.toList().sublist(s.length - 120);
  return keep.toSet();
}

/// App start par (ya naye session par) notified list SharedPreferences se bharo.
Future<void> loadNotifiedCache() async {
  try {
    final sp = await SharedPreferences.getInstance();
    _lastSeenCache = sp.getString(_kLastSeen) ?? '';
    _notifiedIds.addAll(_notifiedFrom(sp));
  } catch (_) {}
}

/// Yeh event pehle (main ya bg, kisi bhi isolate ne) notify ho chuka hai?
bool alreadyNotified(String eventId) =>
    eventId.isNotEmpty && _notifiedIds.contains(eventId);

void markMainHeartbeat() {
  SharedPreferences.getInstance().then((sp) =>
      sp.setInt(_kHeartbeat, DateTime.now().millisecondsSinceEpoch));
}

void markLastSeen(String eventId) {
  if (eventId.isEmpty) return;
  _lastSeenCache = eventId;
  markNotified(eventId);
  SharedPreferences.getInstance().then((sp) => sp.setString(_kLastSeen, eventId));
}

/// Sirf notified list mein daalo (friend messages ke liye — bg admin watermark
/// ko chheda nahi jata).
///
/// ⚠️ Read-modify-write: har isolate ka apna in-memory cache hota hai, is liye
/// likhne se pehle disk se reload + merge — warna ek isolate doosre ke likhe IDs
/// mita deta hai aur loop wapas aa jata hai.
void markNotified(String eventId) {
  if (eventId.isEmpty) return;
  _notifiedIds.add(eventId);
  SharedPreferences.getInstance().then((sp) async {
    try {
      await sp.reload();
      final merged = _capNotified(_notifiedFrom(sp)..addAll(_notifiedIds));
      _notifiedIds
        ..clear()
        ..addAll(merged);
      await sp.setString(_kNotifiedIds, jsonEncode(merged.toList()));
    } catch (_) {}
  });
}

Future<void> _bgInit() async {
  _inBgIsolate = true;
  // bg isolate (FGS keep-alive): yahan se show hone wali notification par user
  // quick-reply kare to bg callback fire hona chahiye — isliye yahan bhi
  // onDidReceiveBackgroundNotificationResponse REGISTER karna zaroori hai
  // (warna app-kill ke baad reply silently gum ho jata hai).
  const a = AndroidInitializationSettings('@drawable/ic_stat_admin');
  const i = DarwinInitializationSettings();
  await _n.initialize(const InitializationSettings(android: a, iOS: i),
      onDidReceiveBackgroundNotificationResponse: _onBgNotifResponse);
}

Future<void> _bgNotifierLoop() async {
  while (true) {
    try {
      await _bgNotifierOnce();
    } catch (_) {}
    await Future.delayed(const Duration(seconds: 15));
  }
}

Future<void> _bgNotifierOnce() async {
  final sp = await SharedPreferences.getInstance();
  // ⚠️ SharedPreferences ka har isolate mein apna in-memory cache hota hai —
  // doosre isolate (main) ka likha watermark yahan nazar nahi aata. Is liye
  // har chakkar par disk se reload (warna ek hi message ki notification har
  // 15s par dobara aati rehti thi).
  try {
    await sp.reload();
  } catch (_) {}
  // main isolate zinda (recent heartbeat) -> woh notif handle karta hai.
  final hb = sp.getInt(_kHeartbeat) ?? 0;
  if (DateTime.now().millisecondsSinceEpoch - hb < 60000) return;
  // Matrix session (main app login par isi ko likhta hai).
  final raw = sp.getString('mx_session_v2');
  if (raw == null || raw.isEmpty) return;
  final j = jsonDecode(raw) as Map<String, dynamic>;
  final hs = (j['homeserver'] ?? j['hs'] ?? '') as String;
  final token = (j['access_token'] ?? j['token'] ?? '') as String;
  final roomId = (j['room_id'] ?? j['roomId'] ?? '') as String;
  final userId = (j['user_id'] ?? j['userId'] ?? '') as String;
  if (hs.isEmpty || token.isEmpty || roomId.isEmpty) return;
  // room ka aakhri message.
  // limit=5 — 15s poll mein ek se zyada message aa sakta hai; sirf pehla
  // dekhne se baqi unread hamesha ke liye chhoot jate the.
  final uri = Uri.parse('$hs/_matrix/client/v3/rooms/'
      '${Uri.encodeComponent(roomId)}/messages?dir=b&limit=5');
  final r = await http.get(uri, headers: {'Authorization': 'Bearer $token'})
      .timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) return;
  final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final chunk = body['chunk'];
  if (chunk is! List || chunk.isEmpty) return;
  final lastSeen = sp.getString(_kLastSeen) ?? '';
  // ⚠️ ASLI GUARD = notified IDs ka set (disk se, reload ke baad). Sirf
  // `evId == lastSeen` check kaafi NAHI tha: do unread messages par har 15s
  // par A → B → A → B ping-pong hota tha (ek hi watermark do ke liye).
  final notified = _notifiedFrom(sp);
  _notifiedIds
    ..clear()
    ..addAll(notified);
  String? newest;
  String? newestText;
  final List<String> toMark = [];
  for (final raw in chunk) {
    if (raw is! Map) continue;
    final e = Map<String, dynamic>.from(raw);
    if (e['type'] != 'm.room.message') continue;
    final sender = e['sender'] as String?;
    if (sender == null || sender == userId) continue; // apna message nahi
    if (sender != kAdmin) continue; // sirf admin
    final evId = e['event_id'] as String?;
    if (evId == null || evId.isEmpty) continue;
    if (notified.contains(evId) || evId == lastSeen) continue;
    // chunk dir=b hai -> pehla hi SAB SE NAYA message. Sirf usi ki notification
    // (WhatsApp jaisa: ek waqt mein ek hi notification).
    if (newest == null) {
      newestText = _notifText(e['content']);
      if (newestText == null) continue;
      newest = evId;
    }
    toMark.add(evId);
  }
  if (newest == null || newestText == null) {
    // Admin room mein kuch naya nahi -> FRIEND rooms dekho (app kill par bhi
    // doosre user ka message notify ho).
    await _bgNotifyFriends(sp, hs, token, userId, notified);
    return;
  }
  // Naye + us se purane sab ko notified mark karo — warna purana message agle
  // chakkar par "naya" ban kar dobara notify hota hai (loop).
  for (final id in toMark) {
    _notifiedIds.add(id);
  }
  final keep = _capNotified(_notifiedIds);
  _notifiedIds
    ..clear()
    ..addAll(keep);
  // Pehle watermark + set likho, phir notification — warna main + bg isolate
  // dono ek hi message dekh kar do notification bhej dete the (check-then-act).
  _lastSeenCache = newest;
  await sp.setString(_kLastSeen, newest);
  await sp.setString(_kNotifiedIds, jsonEncode(keep.toList()));
  _qrLog('BG notify id=$newest');
  await showAdminReply(newestText);
}

/// App kill hone par FRIEND messages ki notification.
///
/// Pehle bg loop sirf admin room (`mx_session_v2.room_id`) scan karta tha, is
/// liye doosre user ka message aane par notification NAHI jata tha. Friend
/// rooms `jaat_friend_rooms` (SharedPreferences) se padhte hain — wahi list
/// main isolate likhta hai.
Future<void> _bgNotifyFriends(SharedPreferences sp, String hs, String token,
    String userId, Set<String> notified) async {
  final raw = sp.getString('jaat_friend_rooms');
  if (raw == null || raw.isEmpty) return;
  final decoded = jsonDecode(raw);
  if (decoded is! List) return;
  for (final e in decoded) {
    if (e is! Map) continue;
    final rid = e['roomId']?.toString() ?? '';
    if (rid.isEmpty || e['hidden'] == true) continue;
    final nick = e['nickname']?.toString() ?? '';
    final fid = e['friendId']?.toString() ?? '';
    final name =
        nick.isNotEmpty ? nick : (fid.isNotEmpty ? fid : 'JAAT WiFi — Dost');
    final hit = await _bgNewestIn(hs, token, rid, userId, notified);
    if (hit == null) continue;
    for (final id in hit.sublist(2)) {
      notified.add(id);
    }
    final keep = _capNotified(notified);
    notified
      ..clear()
      ..addAll(keep);
    await sp.setString(_kNotifiedIds, jsonEncode(keep.toList()));
    _qrLog('BG friend notify id=${hit[0]}');
    await showFriendReply(hit[1], name, rid);
    return; // ek poll mein ek hi notification
  }
}

/// Ek room ka sab se naya (non-mine, non-notified) message.
/// Return: `[eventId, text, ...bache hue ids]` ya null.
Future<List<String>?> _bgNewestIn(String hs, String token, String roomId,
    String userId, Set<String> notified) async {
  final uri = Uri.parse('$hs/_matrix/client/v3/rooms/'
      '${Uri.encodeComponent(roomId)}/messages?dir=b&limit=5');
  final r = await http.get(uri, headers: {'Authorization': 'Bearer $token'})
      .timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) return null;
  final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final chunk = body['chunk'];
  if (chunk is! List) return null;
  String? evId;
  String? text;
  final List<String> mark = [];
  for (final raw in chunk) {
    if (raw is! Map) continue;
    final e = Map<String, dynamic>.from(raw);
    if (e['type'] != 'm.room.message') continue;
    final sender = e['sender'] as String?;
    if (sender == null || sender == userId) continue;
    final id = e['event_id'] as String?;
    if (id == null || id.isEmpty || notified.contains(id)) continue;
    final t = _notifText(e['content']);
    if (t == null) continue;
    if (evId == null) {
      evId = id;
      text = t;
    }
    mark.add(id);
  }
  if (evId == null || text == null) return null;
  return [evId, text, ...mark];
}

/// m.room.message content se notification text (na samajh aaye to null).
String? _notifText(dynamic content) {
  if (content is! Map) return null;
  final msgtype = content['msgtype'] as String?;
  final b = content['body'];
  if (msgtype == 'm.text' || msgtype == 'm.notice') {
    return (b is String && b.isNotEmpty) ? b : 'Naya message';
  }
  if (msgtype == 'm.audio') return 'Voice message';
  if (msgtype == 'm.image') return 'Photo';
  if (msgtype == 'm.video') return 'Video';
  if (msgtype == 'm.file') return (b is String && b.isNotEmpty) ? b : 'File';
  return null;
}

// ---- Foreground service (flutter_foreground_task) ----
// Background mein process ko zinda rakhta hai. Wajah: Android background mein
// app ke process ko freeze/kill kar deta hai -> SyncService ka sync loop ruk
// jata hai -> notifications nahi aati. Foreground service se process "foreground
// bucket" mein rehta hai -> main isolate ka Timer chalta rehta hai -> sync +
// notification aati rehti hai (app home par ho ya recents mein ho).
// type = remoteMessaging (chat app ke liye; dataSync ke 6h/day cap se bachata hai).
Future<void> startBgService() async {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'jaat_bg',
      channelName: 'JAAT WiFi',
      channelDescription: 'Messages sun-ne ke liye background service',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
      playSound: false,
    ),
    iosNotificationOptions: const IOSNotificationOptions(showNotification: true),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      autoRunOnBoot: false,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
  if (!await FlutterForegroundTask.isRunningService) {
    await FlutterForegroundTask.startService(
      serviceTypes: const [ForegroundServiceTypes.remoteMessaging],
      notificationTitle: 'JAAT WiFi',
      notificationText: 'JAAT WiFi connected',
      notificationIcon: const NotificationIcon(metaDataName: 'ic_stat_wifi'),
      callback: _bgKeepAlive,
    );
  }
}

// Bg isolate: sirf process ko alive rakhna hai; asli kaam main isolate
// (SyncService) karta hai jo service ki wajah se background mein bhi chalta hai.
@pragma('vm:entry-point')
void _bgKeepAlive() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveTask());
}

class _KeepAliveTask extends TaskHandler {
  _KeepAliveTask();
  // Ek hi isolate mein do loop na banein (service dobara start ho to bhi).
  static bool _loopStarted = false;
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // bg isolate: notif plugin init + background notifier loop (app kill par).
    await _bgInit();
    if (!_loopStarted) {
      _loopStarted = true;
      unawaited(_bgNotifierLoop());
    }
  }
  @override
  void onRepeatEvent(DateTime timestamp) {}
  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
