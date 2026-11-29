import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_config.dart';

// Official index.html ke endpoints / fields — wahi yahan Dart mein.
// Server :8100 (SRV), Router :192.168.20.1, Matrix hs (session se).

const String kSrv = AppConfig.server;
const String kRouter = AppConfig.router;
const String kAdmin = AppConfig.adminUserId;
const String kWatchBase = AppConfig.watchBase;

class AppData {
  final String? name;
  final String? mac;
  final num? sig;
  final String? band;
  final String? state; // expired | preauth | (authenticated)
  final num? net; // 0 => internet provider issue
  final Map<String, dynamic> wx;
  final String? ann;
  final String? bcap;
  final num? days; // seconds remaining
  final num? used; // bytes used
  final num? exp; // key expiry unix sec
  final Map<String, dynamic> pray;
  // Free 500MB daily (server /app?action=info -> free):
  // {st: none|active|done, reason, used, limit, left, left_bytes, left_secs,
  //  total_days, today_collected}
  final Map<String, dynamic> free;
  // conn: paid | free | splash | offline (server _conn())
  final String? conn;
  // info response stale/age (server cache ki haalat)
  final bool? stale;

  AppData(this.name, this.mac, this.sig, this.band, this.state, this.net,
      this.wx, this.ann, this.bcap, this.days, this.used, this.exp, this.pray,
      this.free, this.conn, this.stale);

  factory AppData.fromJson(Map<String, dynamic> j) => AppData(
        j['name'] as String?,
        j['mac'] as String?,
        j['sig'] as num?,
        j['band'] as String?,
        j['state'] as String?,
        j['net'] as num?,
        (j['wx'] is Map) ? Map<String, dynamic>.from(j['wx']) : const {},
        j['ann'] as String?,
        j['bcap'] as String?,
        j['days'] as num?,
        j['used'] as num?,
        j['exp'] as num?,
        (j['pray'] is Map) ? Map<String, dynamic>.from(j['pray']) : const {},
        (j['free'] is Map) ? Map<String, dynamic>.from(j['free']) : const {},
        j['conn'] as String?,
        j['stale'] as bool?,
      );
}

/// freecollect ka jawab — result + naya free/conn object (foran UI update).
class FreeResult {
  final String res;
  final Map<String, dynamic> free;
  final String? conn;
  FreeResult(this.res, this.free, this.conn);
}

class LoginResult {
  final String? mac;
  final String? key;
  final String? name;
  final String? error;
  final AppData? data;
  LoginResult(this.mac, this.key, this.name, this.error, this.data);
}

class AlertItem {
  final int id;
  final String msg;
  final int ts;
  final String kind;
  final int? exp;
  AlertItem(this.id, this.msg, this.ts, this.kind, this.exp);
}

class UpdateInfo {
  final int ver;
  final String name;
  final String url;
  final String? notes;
  UpdateInfo(this.ver, this.name, this.url, this.notes);
}

class MatrixSession {
  final String hs;
  final String token;
  final String userId;
  final String roomId;
  final String? displayname;
  // JAAT shareable ID (JAAT-XXXXXX). Purane cached sessions mein nahi hota —
  // optional positional param rakha hai taake 5-arg callers na tootें.
  final String fid;
  MatrixSession(this.hs, this.token, this.userId, this.roomId, this.displayname,
      [this.fid = '']);
  factory MatrixSession.fromJson(Map<String, dynamic> j) => MatrixSession(
        (j['homeserver'] ?? j['hs'] ?? '') as String,
        (j['access_token'] ?? j['token'] ?? '') as String,
        (j['user_id'] ?? j['userId'] ?? '') as String,
        (j['room_id'] ?? j['roomId'] ?? '') as String,
        j['displayname'] as String?,
        j['fid']?.toString() ?? '',
      );
}

class ChatMsg {
  final String id;
  final int ts;
  final bool mine;
  final bool pending;
  final bool fail;
  final Map<String, dynamic> c;
  // transaction_id — send ke waqt set, sync se aaye event (unsigned.transaction_id)
  // se match kar ke pending message ko replace karne ke liye (double-message fix).
  final String? txn;
  ChatMsg(this.id, this.ts, this.mine, this.pending, this.fail, this.c, [this.txn]);

  // local DB cache ke liye serialize (pending messages cache mein nahi jaati).
  Map<String, dynamic> toJson() => {
        'id': id,
        'ts': ts,
        'mine': mine,
        'pending': pending,
        'fail': fail,
        'c': c,
        'txn': txn,
      };
  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
        (j['id'] ?? '') as String,
        (j['ts'] ?? 0) as int,
        (j['mine'] ?? false) as bool,
        (j['pending'] ?? false) as bool,
        (j['fail'] ?? false) as bool,
        (j['c'] is Map) ? Map<String, dynamic>.from(j['c'] as Map) : <String, dynamic>{},
        j['txn'] as String?,
      );
}

// Matrix HTTP error — non-2xx status ya errcode wale responses.
// errcode M_UNKNOWN_TOKEN / M_LIMIT_EXCEEDED ko caller alag handle karta hai.
class MxError implements Exception {
  final int status;
  final String errcode;
  final String error;
  final int? retryAfterMs;
  MxError(this.status, this.errcode, this.error, this.retryAfterMs);
  @override
  String toString() => 'MxError $status $errcode $error';
}

class Api {
  static Future<LoginResult> login() async {
    try {
      final r = await http.get(Uri.parse('$kSrv/app?action=login')).timeout(const Duration(seconds: 8));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j.containsKey('error')) return LoginResult(null, null, null, j['error'] as String?, null);
      final mac = j['mac'] as String?;
      final key = j['key'] as String?;
      return LoginResult(mac, key, j['name'] as String?, null, AppData.fromJson(j));
    } catch (e) {
      // user ko raw exception (TimeoutException...) NAHI dikhate — sirf friendly message.
      return LoginResult(null, null, null, 'Server se rabta nahi — WiFi check karein', null);
    }
  }

  static Future<AppData?> info(String mac, String key) async {
    try {
      final r = await http.get(Uri.parse('$kSrv/app?action=info&mac=$mac&key=$key')).timeout(const Duration(seconds: 12));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      // server 'ok' ko 1 (int) ya true (bool) dono tarah bhejta hai — dono accept.
      if (j['ok'] == true || j['ok'] == 1) return AppData.fromJson(j);
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Free 500MB daily collect (server action `freecollect`).
  /// Return: FreeResult(res, free, conn) — res: OK | RECONNECTED | ALREADY |
  /// PAID | ERR; null = network/timeout.
  static Future<FreeResult?> freeCollect(String mac, String key) async {
    try {
      final r = await http
          .get(Uri.parse(
              '$kSrv/app?action=freecollect&mac=$mac&key=$key'))
          .timeout(const Duration(seconds: 30));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final res = (j['result'] ?? 'ERR') as String;
      final f = (j['free'] is Map)
          ? Map<String, dynamic>.from(j['free'] as Map)
          : const <String, dynamic>{};
      return FreeResult(res, f, j['conn'] as String?);
    } catch (_) {
      return null;
    }
  }

  static Future<List<AlertItem>> alerts(String mac, String key) async {
    try {
      final r = await http.get(Uri.parse('$kSrv/app?action=alerts&mac=$mac&key=$key&since=0')).timeout(const Duration(seconds: 8));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j['ok'] != true && j['ok'] != 1) return [];
      final list = (j['a'] as List? ?? []);
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        return AlertItem((m['id'] ?? 0) as int, (m['msg'] ?? '') as String,
            (m['ts'] ?? 0) as int, (m['kind'] ?? 'custom') as String, m['exp'] as int?);
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Radar / signal map ke liye phone ki live location. Peer/timeout silently
  /// ignore — reporting loop agle tick par dobara koshish karega.
  static Future<bool> apploc(String mac, String key, double lat, double lng, double acc) async {
    try {
      final q = Uri.parse('$kSrv/apploc').replace(queryParameters: {
        'mac': mac,
        'key': key,
        'lat': lat.toStringAsFixed(6),
        'lng': lng.toStringAsFixed(6),
        'acc': acc.round().toString(),
      });
      final r = await http.get(q).timeout(const Duration(seconds: 8));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      return j['ok'] == true || j['ok'] == 1;
    } catch (_) {
      return false;
    }
  }

  static Future<UpdateInfo?> checkUpdate(int cur, {String? abi}) async {
    try {
      final q = Uri.parse('$kSrv/app/update').replace(queryParameters: {
        'cur': '$cur',
        't': '${DateTime.now().millisecondsSinceEpoch}',
        if (abi != null && abi.isNotEmpty) 'abi': abi,
      });
      final r = await http.get(q).timeout(const Duration(seconds: 8));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j.containsKey('ver') && j.containsKey('url')) {
        return UpdateInfo((j['ver'] ?? 0) as int, (j['name'] ?? '') as String, j['url'] as String, j['notes'] as String?);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ---------------- Matrix ----------------
  static Future<MatrixSession?> matrixRegister() async {
    try {
      final r = await http.get(Uri.parse('$kRouter/cgi-bin/matrix_login.sh')).timeout(const Duration(seconds: 45));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final s = MatrixSession.fromJson(j);
      if (s.token.isEmpty || s.hs.isEmpty) return null;
      return s;
    } catch (_) {
      return null;
    }
  }

  // JAAT ID (JAAT-XXXXXX) → Matrix user_id. Server :8100 /fidlookup use karta
  // hai (wahi appauth mac+key jo baqi /app calls karte hain).
  static String normalizeFid(String raw) => raw.trim().toUpperCase()
      .replaceFirst(RegExp(r'^JAAT-'), '');

  static Future<Map<String, dynamic>?> fidLookup(
      String mac, String key, String fid) async {
    try {
      final u = Uri.parse('$kSrv/fidlookup').replace(queryParameters: {
        'mac': mac,
        'key': key,
        'fid': normalizeFid(fid),
      });
      final r = await http.get(u).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      return (j is Map<String, dynamic>) ? j : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------- session cache ----------------
  // v2: purani mx_session cache (jo galat/khali DM room rakhti thi) ignore karo —
  // har install par fresh register hoga aur mac_bridge (fix) asli history room dega.
  static const _kSess = 'mx_session_v2';

  // Har launch par matrixRegister() fresh na ho — cached session reuse karo.
  // Sirf M_UNKNOWN_TOKEN (token invalid) par re-register hota hai.
  static Future<MatrixSession?> cachedSession() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kSess);
    if (raw == null || raw.isEmpty) return null;
    try {
      final s = MatrixSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (s.token.isEmpty || s.hs.isEmpty) return null;
      return s;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveSession(MatrixSession s) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kSess, jsonEncode({
      'homeserver': s.hs,
      'access_token': s.token,
      'user_id': s.userId,
      'room_id': s.roomId,
      'displayname': s.displayname,
      'fid': s.fid,
    }));
  }

  static Future<void> clearSession() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kSess);
  }

  // Global /sync filter — timeline limit chhota (20) taake initial sync tez khule.
  // Presence events ALLOW (types hataya) — task 1 ke liye admin presence sync se aati hai.
  // Kisi specific user ka presence alag /presence/{id}/status se (15s) refresh hota hai.
  static Map<String, dynamic> syncFilter(String roomId) => {
        'room': {'rooms': [roomId], 'timeline': {'limit': 20}, 'state': {'lazy_load_members': true}},
        'account_data': {'types': []},
      };

  // Multi-room (friend chat) — admin + saare friend rooms ek /sync mein.
  // NOTE: `room.rooms` whitelist yahan NAHI lagani. Kai baar dost doosri
  // device se add hota hai aur uska invite/naya room is phone ke local cache
  // me pehle se hota hi nahi — whitelist ki wajah se wo room /sync me kabhi
  // aata hi nahi aur message "deliver" hone ke bawajood UI me nahi dikhta.
  // Server-side filter sirf timeline size limit karta hai; har joined/invited
  // room aayega aur _applySync usse friend room ke tarah register kar lega.
  static Map<String, dynamic> syncFilterFor(List<String> roomIds) => {
        'room': {'timeline': {'limit': 20}, 'state': {'lazy_load_members': true}},
        // m.direct account data — doosre device parbanaye gaye DM rooms yahan se milete hain.
        'account_data': {'types': ['m.direct']},
      };

  static Uri mxUri(String hs, String path, [Map<String, String>? q]) {
    var u = Uri.parse('$hs/_matrix/client/v3$path');
    if (q != null) u = u.replace(queryParameters: {...u.queryParameters, ...q});
    return u;
  }

  static Future<Map<String, dynamic>> mxGet(String hs, String token, String path, [Map<String, String>? q]) =>
      _mxRequest(() => http.get(mxUri(hs, path, q), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 12)));

  // /sync long-poll ke liye: server timeout=25000 (25s) tak response hold karta hai,
  // isliye client timeout 35s — warna request 12s par abort ho kar timeline kabhi
  // advance nahi hoti (chat frozen / empty bug).
  static Future<Map<String, dynamic>> mxGetSync(String hs, String token, String path, [Map<String, String>? q]) =>
      _mxRequest(() => http.get(mxUri(hs, path, q), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 35)));

  // /messages — chat history (dir=b = newest-first, app reverse karke dikhata hai).
  // from=<start token> par purani (aur bhi purani) history paginate hoti hai.
  static Future<Map<String, dynamic>> mxGetMessages(String hs, String token, String roomId,
          {String? from, int limit = 50}) =>
      mxGet(hs, token, '/rooms/${Uri.encodeComponent(roomId)}/messages', {
        'dir': 'b',
        'limit': '$limit',
        if (from != null && from.isNotEmpty) 'from': from,
      });

  static Future<Map<String, dynamic>> mxPost(String hs, String token, String path, Object? body) =>
      _mxRequest(() => http.post(mxUri(hs, path),
          headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 12)));

  static Future<Map<String, dynamic>> mxPut(String hs, String token, String path, Object? body) =>
      _mxRequest(() => http.put(mxUri(hs, path),
          headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 12)));

  static String? mxAvatarThumbnailUrl(String hs, String avatarUrl, {int size = 96}) {
    if (!avatarUrl.startsWith('mxc://')) return null;
    final path = avatarUrl.replaceFirst('mxc://', '');
    // Is Synapse par client/v1/media/thumbnail hi kaam karta hai.
    return '$hs/_matrix/client/v1/media/thumbnail/$path?width=$size&height=$size&method=scale';
  }

  /// Apna Matrix profile (displayname + avatar_url) fetch karein.
  static Future<Map<String, dynamic>> mxProfile(
      String hs, String token, String userId) async {
    try {
      return await mxGet(
          hs, token, '/profile/${Uri.encodeComponent(userId)}');
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// Profile picture ka mxc:// URL Matrix par save karein.
  static Future<bool> mxSetAvatarUrl(
      String hs, String token, String userId, String avatarUrl) async {
    try {
      await mxPut(
          hs,
          token,
          '/profile/${Uri.encodeComponent(userId)}/avatar_url',
          {'avatar_url': avatarUrl});
      return true;
    } catch (_) {
      return false;
    }
  }

  // non-2xx ya errcode wale response par MxError throw — pehle `http` error body ko
  // silently map bana deta tha, jisse 429/M_UNKNOWN_TOKEN kabhi pakre nahi aate the.

  // ---------------- friend chat (Phase 1) ----------------
  // Matrix user_id = '@<localpart>:matrix.lan'. User sirf localpart (Matrix ID ka
  // pehla hissa, e.g. m70cba3a3cbd6) daalta hai; '@' + ':matrix.lan' inbuilt auto.
  static String mxUserIdFromLocalpart(String localpart) =>
      '@${localpart.trim().replaceAll('@', '').replaceAll(':matrix.lan', '')}:matrix.lan';

  // Kya yeh user exists? profile GET -> 200 = hai, 404/error = nahi.
  static Future<bool> mxUserExists(String hs, String token, String localpart) async {
    try {
      await mxGet(hs, token, '/profile/${Uri.encodeComponent(mxUserIdFromLocalpart(localpart))}');
      return true;
    } catch (_) {
      return false;
    }
  }

  // Dost ke saath 1:1 DM room (is_direct, invite sirf dost — admin nahi).
  // Wahi pattern jo mac_bridge create_dm_room karta hai.
  static Future<String?> mxCreateRoom(String hs, String token,
      {required String inviteUserId, required String name}) async {
    try {
      final body = <String, dynamic>{
        if (name.isNotEmpty) 'name': name,
        'invite': [inviteUserId],
        'is_direct': true,
        'preset': 'trusted_private_chat',
        'visibility': 'private',
      };
      final j = await mxPost(hs, token, '/createRoom', body);
      final rid = j['room_id'] as String?;
      return (rid != null && rid.isNotEmpty) ? rid : null;
    } catch (_) {
      return null;
    }
  }

  // ---------- DM dedupe: ek hi 1:1 room dono taraf ----------
  static Future<Map<String, dynamic>> mxAccountData(
          String hs, String token, String type) =>
      mxGet(hs, token, '/account_data/${Uri.encodeComponent(type)}');

  static Future<void> mxSetAccountData(
          String hs, String token, String type, Map<String, dynamic> data) =>
      mxPut(hs, token, '/account_data/${Uri.encodeComponent(type)}', data);

  static Future<List<String>> mxJoinedRooms(String hs, String token) async {
    try {
      final j = await mxGet(hs, token, '/joined_rooms');
      return (j['joined_rooms'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
    } catch (_) {
      return const <String>[];
    }
  }

  static Future<Set<String>> mxRoomMembers(
      String hs, String token, String roomId) async {
    try {
      final j = await mxGet(
          hs, token, '/rooms/${Uri.encodeComponent(roomId)}/joined_members');
      final joined = j['joined'];
      if (joined is Map) return joined.keys.map((e) => e.toString()).toSet();
    } catch (_) {}
    return <String>{};
  }

  /// Pehle se maujood direct room dhoondo: m.direct account data + 2-member
  /// joined rooms. Admin/support room always `excludeRoomId` se bahar rakha
  /// jaata hai — friend chats sirf 1:1 hote hain.
  static Future<String?> mxFindDmRoom(
    String hs,
    String token, {
    required String myUserId,
    required String friendUserId,
    String excludeRoomId = '',
  }) async {
    final candidates = <String>[];
    try {
      final j = await mxAccountData(hs, token, 'm.direct');
      final direct = j[friendUserId];
      if (direct is List) {
        candidates.addAll(direct.map((e) => e.toString()));
      }
    } catch (_) {}
    candidates.addAll(await mxJoinedRooms(hs, token));
    for (final rid in candidates.toSet()) {
      if (rid.isEmpty || rid == excludeRoomId) continue;
      final members = await mxRoomMembers(hs, token, rid);
      if (members.length == 2 &&
          members.contains(myUserId) &&
          members.contains(friendUserId)) {
        return rid;
      }
    }
    return null;
  }

  /// Existing DM reuse karo, warna naya banao aur m.direct mein save karo.
  /// DM room ka `name` set NAHI hota — UI me sirf friend ID / nickname dikhti hai.
  static Future<String?> mxFindOrCreateDm(
    String hs,
    String token, {
    required String myUserId,
    required String friendUserId,
    String excludeRoomId = '',
  }) async {
    final existing = await mxFindDmRoom(hs, token,
        myUserId: myUserId,
        friendUserId: friendUserId,
        excludeRoomId: excludeRoomId);
    if (existing != null) return existing;
    final roomId = await mxCreateRoom(hs, token,
        inviteUserId: friendUserId, name: '');
    if (roomId == null) return null;
    try {
      final j = await mxAccountData(hs, token, 'm.direct');
      final data = <String, dynamic>{};
      j.forEach((k, v) => data[k.toString()] = v);
      final list = List<String>.from(
          (data[friendUserId] as List? ?? []).map((e) => e.toString()));
      if (!list.contains(roomId)) list.add(roomId);
      data[friendUserId] = list;
      await mxSetAccountData(hs, token, 'm.direct', data);
    } catch (_) {
      // m.direct likhne mein fail ho to bhi room ban gaya — add flow chalega.
    }
    return roomId;
  }

  static Future<Map<String, dynamic>> _mxRequest(Future<http.Response> Function() run) async {
    final r = await run();
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw MxError(r.statusCode, '', 'invalid JSON', null);
    }
    if (r.statusCode < 200 || r.statusCode >= 300 || j['errcode'] != null) {
      throw MxError(r.statusCode, (j['errcode'] ?? '') as String, (j['error'] ?? '') as String,
          (j['retry_after_ms'] is num) ? (j['retry_after_ms'] as num).toInt() : null);
    }
    return j;
  }

  /// Typing indicator (ephemeral event). `timeout` ms baad server khud false
  /// kar deta hai — isliye client ko "stop" bhejna zaroori nahi, lekin bhejte hain.
  static Future<void> mxTyping(
      String hs, String token, String roomId, String userId, bool typing) async {
    try {
      await mxPut(
          hs,
          token,
          '/rooms/${Uri.encodeComponent(roomId)}/typing/${Uri.encodeComponent(userId)}',
          {'typing': typing, 'timeout': 10000});
    } catch (_) {
      // typing best-effort hai — fail ho to chat par asar nahi.
    }
  }

  static String mxRedactPath(String roomId, String eventId) =>
      '/_matrix/client/v3/rooms/${Uri.encodeComponent(roomId)}/redact/${Uri.encodeComponent(eventId)}';

  /// Matrix redaction — event content (including media URL) server se hat jata hai.
  static Future<bool> mxRedact(
      String hs, String token, String roomId, String eventId,
      {String reason = ''}) async {
    try {
      final r = await http
          .post(
            Uri.parse('$hs${mxRedactPath(roomId, eventId)}'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(reason.isEmpty ? <String, dynamic>{} : {'reason': reason}),
          )
          .timeout(const Duration(seconds: 20));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static List<String> mxDownloadPaths(String hs, String mxc) {
    final path = mxc.replaceFirst('mxc://', '');
    // Is Synapse par sirf client/v1/media/download kaam karta hai — pehle yahi.
    // Baaki standard paths doosre homeservers ke liye fallback.
    return <String>[
      '$hs/_matrix/client/v1/media/download/$path',
      '$hs/_matrix/media/v3/download/$path',
      '$hs/_matrix/media/r0/download/$path',
    ];
  }

  static Future<List<int>> mxDownload(String hs, String token, String mxc) async {
    final candidates = Api.mxDownloadPaths(hs, mxc);
    Object? last;
    for (final u in candidates) {
      try {
        final r = await http
            .get(Uri.parse(u), headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 30));
        if (r.statusCode == 200) return r.bodyBytes;
        last = Exception('media ${r.statusCode}');
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('media download fail');
  }

  static Future<String> mxUpload(String hs, String token, String filename, String mime, List<int> bytes) async {
    final url = Uri.parse('$hs/_matrix/media/v3/upload?filename=${Uri.encodeComponent(filename)}');
    // 180s — bari video/voice files (40MB+) ko slow/ghani WiFi par bhi waqt
    // mile. 30s chhota tha, is liye bari videos "send nahi hui" lagti thin.
    // Har baar try/catch — 40MB upload slow WiFi par aksar timeout hota hai;
    // bina guard TimeoutException seedha caller tak jata tha (crash).
    late http.Response r;
    try {
      r = await http.post(url,
          headers: {'Authorization': 'Bearer $token', 'Content-Type': mime}, body: bytes).timeout(const Duration(seconds: 180));
    } on TimeoutException {
      throw Exception('upload timeout');
    } catch (e) {
      throw Exception('upload fail: $e');
    }
    // HTML error page / captive portal / non-JSON 5xx par jsonDecode phnt jata
    // tha — pehle status dekho, phir decode.
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('upload: invalid JSON (${r.statusCode})');
    }
    if (r.statusCode != 200) throw Exception('${r.statusCode} ${j['errcode']}');
    return j['content_uri'] as String;
  }
}
