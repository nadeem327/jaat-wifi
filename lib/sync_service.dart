import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'api.dart';
import 'chat_friends_logic.dart';
import 'chat_notification_logic.dart';
import 'chat_ui_logic.dart';
import 'notif.dart';

// Friend 1:1 chat room — admin room ki tarah alag state (messages, history,
// pagination) rakhta hai. Admin room sirf main SyncService fields par chalta hai
// (backward-compat); friend rooms is map mein.
class FriendRoom {
  FriendRoom(this.roomId, this.friendId,
      {this.nickname = '', this.lastMsg = '', this.lastTs = 0, this.unread = 0,
       this.readEventId = '', this.readTs = 0, this.hidden = false});
  final String roomId;
  // Matrix user_id (UI mein nahi dikhta) — short ID yahin se nikalta hai.
  String friendId;
  String nickname; // local-only rename; Matrix par kabhi save nahi hota
  String lastMsg;
  int lastTs;
  int unread;
  // Friend room ke apne receipts (double tick) — admin ke alag.
  String readEventId;
  int readTs;
  // Duplicate rooms mein se sirf ek ko list mein dikhana hai.
  bool hidden;
  String get displayName => friendDisplayName(friendId, nickname: nickname);
  String get shortId => shortIdFromUserId(friendId);
  final ValueNotifier<List<ChatMsg>> msgs = ValueNotifier(<ChatMsg>[]);
  final Set<String> seenIds = {};
  bool histLoaded = false;
  bool histFailed = false;
  bool hasMore = false;
  String prevBatch = '';
  bool loadingOlder = false;
  void dispose() {
    msgs.dispose();
  }
}

// Global Matrix sync engine — poori app mein EK hi loop (home + chat dono isse
// sunte hain). Chat screen sirf UI hai; saara data yahan se aata hai.
// - long-poll /sync (timeout=30000, set_presence=online) har screen par.
// - Messages local DB (sqflite) cache — chat kholte hi foran dikhte hain.
// - Receipts (admin m.read -> double-tick), presence (online/last seen),
//   unread_notifications (badge) — sab yahan process hote hain.
class SyncService {
  SyncService._();
  static final SyncService I = SyncService._();

  // ---- shared state (screens listen) ----
  final ValueNotifier<List<ChatMsg>> msgs = ValueNotifier(<ChatMsg>[]);
  final ValueNotifier<int> unread = ValueNotifier(0);
  final ValueNotifier<bool> adminOnline = ValueNotifier(false);
  final ValueNotifier<int> adminLastActiveAgo = ValueNotifier(0); // ms (last_active_ago)
  final ValueNotifier<bool> syncing = ValueNotifier(false);
  /// Pehla /sync mukammal hua? Chat list ka shimmer SIRF isi par rukta hai.
  /// (Pehle `msgs.isEmpty && friendRooms.isEmpty` par tha — isliye offline ya
  /// bilkul khaali chat par shimmer hamesha chalta rehta tha = "loading poori
  /// nahi hoti".)
  final ValueNotifier<bool> firstSyncDone = ValueNotifier(false);
  final ValueNotifier<int> consecFail = ValueNotifier(0);
  /// Session khatam (M_UNKNOWN_TOKEN) — loop ruk jata hai aur UI user ko
  /// "dobara login" dikhata hai. Pehle yahan chupke se naya account ban jata
  /// tha (user ko kuch pata hi nahi chalta tha).
  final ValueNotifier<bool> sessionExpired = ValueNotifier(false);
  final ValueNotifier<bool> histLoaded = ValueNotifier(false);
  final ValueNotifier<bool> histFailed = ValueNotifier(false);
  final ValueNotifier<bool> hasMore = ValueNotifier(false);
  final ValueNotifier<String> prevBatch = ValueNotifier('');
  final ValueNotifier<int> adminReadTs = ValueNotifier(0);
  final ValueNotifier<String> adminReadEventId = ValueNotifier('');
  final ValueNotifier<bool> chatVisible = ValueNotifier(false);
  // typing badalne par UI rebuild (plain Map ka koi listener nahi hota)
  final ValueNotifier<int> typingRev = ValueNotifier(0);
  // reactions badalne par UI rebuild — eventId → emoji → (count, mera)
  final ValueNotifier<int> reactionRev = ValueNotifier(0);
  final Map<String, Map<String, _ReactionCount>> _reactions = {};

  /// Jo m.reaction events gin liye ja chuke hain (do-bar count na ho).
  final Set<String> _seenReactionIds = {};

  MatrixSession? session;
  String _since = '';
  bool _running = false;
  bool _paused = false;
  bool _background = false;
  bool _attached = false;
  final Set<String> _seenIds = {};
  // typing state — roomId -> (userId -> expiry ms). Har sync par replace hota hai.
  final Map<String, Map<String, int>> _typing = {};
  int _txnSeq = 0;
  Database? _db;
  bool _loadingOlder = false;
  String _lastReadId = '';
  String _lastSentText = '';
  int _lastSentAt = 0;
  // pehla /sync seed hota hai (purane messages) -> notif NAHI; baad ke naye par notif
  bool _seeded = false;
  Timer? _presenceT;
  // last known presence cache — "online" kuch dair baad na gayab ho (flapping)
  bool _cachedOnline = false;
  int _cachedOnlineAt = 0; // ms
  // ---- friend chats (Phase 2) ----
  final Map<String, FriendRoom> friendRooms = {};
  final List<String> _extraRooms = []; // /sync filter mein include hone wale friend rooms
  // UI ko batata hai ki friend list / unread change hua (plain Map ka koi listener nahi).
  final ValueNotifier<int> friendRoomsRev = ValueNotifier(0);
  final ValueNotifier<String> activeFriendRoom = ValueNotifier('');
  // Friend header ke liye online / last seen (admin se alag).
  final ValueNotifier<bool> friendOnline = ValueNotifier(false);
  final ValueNotifier<int> friendLastActiveAgo = ValueNotifier(0);
  // Kitne friends (users) online hain — main screen ke chat button par.
  final ValueNotifier<int> friendsOnline = ValueNotifier(0);
  // friendId -> last_active_ago (ms); presence event + 15s fetch se bharta hai.
  final Map<String, int> _friendSeen = {};
  static const _kFriends = 'jaat_friend_rooms';
  static const _kNicks = 'jaat_friend_nicknames';
  static const _kDeletedRooms = 'jaat_deleted_rooms';
  final Map<String, String> _nicks = {};
  final Set<String> _deletedRooms = {};
  final Set<String> _checkingRooms = {}; // member-check chal rahe rooms (dedupe)
  void _bumpFriends() => friendRoomsRev.value++;

  Future<void> _saveFriendRooms() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        _kFriends,
        jsonEncode(friendRooms.values
            .map((fr) => {
                  'roomId': fr.roomId,
                  'friendId': fr.friendId,
                  'nickname': fr.nickname,
                  'lastMsg': fr.lastMsg,
                  'lastTs': fr.lastTs,
                  'readEventId': fr.readEventId,
                  'readTs': fr.readTs,
                  'hidden': fr.hidden,
                })
            .toList()));
    } catch (_) {}
  }

  Future<void> _restoreFriendRooms() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final delRaw = sp.getString(_kDeletedRooms);
      if (delRaw != null && delRaw.isNotEmpty) {
        final dj = jsonDecode(delRaw);
        if (dj is List) _deletedRooms.addAll(dj.map((e) => e.toString()));
      }
      final raw = sp.getString(_kFriends);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final nickRaw = sp.getString(_kNicks);
      if (nickRaw != null && nickRaw.isNotEmpty) {
        final nj = jsonDecode(nickRaw);
        if (nj is Map) {
          nj.forEach((k, v) => _nicks[k.toString()] = v.toString());
        }
      }
      for (final e in decoded) {
        if (e is! Map) continue;
        final rid = e['roomId']?.toString() ?? '';
        if (rid.isEmpty || friendRooms.containsKey(rid)) continue;
        if (_deletedRooms.contains(rid)) continue;
        final fid = e['friendId']?.toString() ?? '';
        friendRooms[rid] = FriendRoom(
          rid,
          fid,
          nickname: (e['nickname']?.toString() ?? '').isEmpty
              ? (_nicks[fid] ?? '')
              : e['nickname']!.toString(),
          lastMsg: e['lastMsg']?.toString() ?? '',
          lastTs: (e['lastTs'] is num) ? (e['lastTs'] as num).toInt() : 0,
          readEventId: e['readEventId']?.toString() ?? '',
          readTs: (e['readTs'] is num) ? (e['readTs'] as num).toInt() : 0,
          hidden: e['hidden'] == true,
        );
        if (!_extraRooms.contains(rid)) _extraRooms.add(rid);
      }
      // Purani save mein `hidden:true` ho sakta hai (kabhi multi-room group
      // ka non-primary tha) — ab akela hai to foran visible karo.
      _dedupeFriendRooms();
      _bumpFriends();
    } catch (_) {}
  }

  /// Nickname sirf phone mein (SharedPreferences) — Matrix par nahi jaata.
  Future<void> setFriendNickname(String friendId, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      _nicks.remove(friendId);
    } else {
      _nicks[friendId] = clean;
    }
    for (final fr in friendRooms.values) {
      if (fr.friendId == friendId) fr.nickname = _nicks[friendId] ?? '';
    }
    _bumpFriends();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kNicks, jsonEncode(_nicks));
    } catch (_) {}
    await _saveFriendRooms();
  }

  /// Chat list se delete: room local se hatao aur dobara sync se wapas na aaye.
  Future<void> deleteFriendChat(String roomId) async {
    // Admin chat kabhi delete nahi hoti — dost add/delete ke chakkar mein
    // admin room `_deletedRooms` mein aa kar gayab na ho jaye.
    if (roomId == session?.roomId) return;
    final fr = friendRooms.remove(roomId);
    _deletedRooms.add(roomId);
    _extraRooms.remove(roomId);
    if (activeFriendRoom.value == roomId) activeFriendRoom.value = '';
    fr?.dispose();
    _dedupeFriendRooms();
    _bumpFriends();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kDeletedRooms, jsonEncode(_deletedRooms.toList()));
    } catch (_) {}
    await _saveFriendRooms();
    final s = session;
    if (s != null) {
      try {
        await Api.mxPost(
            s.hs, s.token, '/leave/${Uri.encodeComponent(roomId)}', {});
      } catch (_) {}
    }
  }

  /// Selected messages ko local state + sqflite cache se hatao.
  /// Server-side redaction UI se pehle hoti hai (Api.mxRedact).
  Future<void> deleteMessages(Set<String> ids, {String? roomId}) async {
    if (ids.isEmpty) return;
    final fr = roomId != null ? friendRooms[roomId] : null;
    final target = fr?.msgs ?? msgs;
    target.value =
        target.value.where((m) => !ids.contains(m.id)).toList(growable: false);
    for (final id in ids) {
      _seenIds.remove(id);
      fr?.seenIds.remove(id);
    }
    try {
      final db = await _getDb();
      final marks = List.filled(ids.length, '?').join(',');
      await db.delete('msgs',
          where: 'event_id IN ($marks)', whereArgs: ids.toList());
    } catch (_) {}
    if (fr != null) {
      _saveFriendRooms();
      _bumpFriends();
    }
  }

  /// Purane saved rooms mein friendId khali tha (ya room ka naam 'Dost' tha) —
  /// Matrix members se asli dusra user nikal kar ID/naam theek karo.
  Future<void> resolveFriendIds() async {
    final s = session;
    if (s == null) return;
    for (final fr in friendRooms.values.toList()) {
      if (fr.friendId.isNotEmpty &&
          !fr.friendId.toLowerCase().startsWith('dost')) continue;
      final members = await Api.mxRoomMembers(s.hs, s.token, fr.roomId);
      final other = members.firstWhere(
          (id) => id != s.userId && id.isNotEmpty,
          orElse: () => '');
      if (other.isNotEmpty) {
        fr.friendId = other;
        fr.nickname = _nicks[other] ?? '';
        _bumpFriends();
        await _saveFriendRooms();
      }
    }
  }

  // Matrix m.direct account data se bhi friend rooms dhundho (doosri device ne
  // invite bheja ho to /sync ke rooms.invite se pehle hi pata chal jata hai).
  Future<void> _applyDirectAccountData(Map<String, dynamic> j) async {
    final s = session;
    if (s == null) return;
    final events = j['account_data']?['events'];
    if (events is! List) return;
    for (final e in events) {
      if (e is! Map || e['type'] != 'm.direct') continue;
      final content = e['content'];
      if (content is! Map) continue;
      for (final entry in content.entries) {
        final uid = entry.key.toString();
        if (uid == s.userId || uid.isEmpty) continue;
        final rooms = entry.value;
        if (rooms is! List) continue;
        for (final ridValue in rooms) {
          final rid = ridValue.toString();
          if (rid.isEmpty || rid == s.roomId) continue;
          if (_deletedRooms.contains(rid)) continue;
          _registerFriendRoom(rid, friendId: uid);
        }
      }
    }
  }

  // Matrix session tayyar -> attach. Idempotent (same token+room skip).
  void attachSession(MatrixSession s) {
    if (_attached &&
        session != null &&
        session!.token == s.token &&
        session!.roomId == s.roomId) {
      return;
    }
    session = s;
    _attached = true;
    _since = '';
    _seenIds.clear();
    // friend rooms bhi reset (naya session -> naya room set)
    for (final fr in friendRooms.values) {
      fr.dispose();
    }
    friendRooms.clear();
    _extraRooms.clear();
    _restoreFriendRooms(); // fire-and-forget — purane dost wapas aa jayein
    resolveFriendIds(); // purane rooms ka friendId members se bharo
    _bumpFriends();
    _db = null; // room may differ — cache dobara kholo
    // Notified IDs ka cache bharo — app restart ke baad purane message ki
    // notification dobara na aaye.
    loadNotifiedCache();
    msgs.value = <ChatMsg>[];
    firstSyncDone.value = false;
    sessionExpired.value = false;
    unread.value = 0;
    histLoaded.value = false;
    histFailed.value = false;
    hasMore.value = false;
    prevBatch.value = '';
    adminReadTs.value = 0;
    adminReadEventId.value = '';
    _start();
  }

  void detach() {
    _running = false;
    _attached = false;
    _presenceT?.cancel();
    _presenceT = null;
    _connT?.cancel();
    _connT = null;
    session = null;
    msgs.value = <ChatMsg>[];
    firstSyncDone.value = false;
  }

  // ---------- typing ----------
  /// Ephemeral `m.typing` se aaye user ids — apna id nikaal dete hain.
  void _applyTyping(String roomId, dynamic content) {
    if (content is! Map) return;
    final ids = content['user_ids'];
    final now = DateTime.now().millisecondsSinceEpoch;
    final self = session?.userId;
    final m = _typing.putIfAbsent(roomId, () => <String, int>{});
    m.clear();
    if (ids is List) {
      for (final id in ids) {
        if (id is String && id.isNotEmpty && id != self) m[id] = now + 10000;
      }
    }
    typingRev.value++;
  }

  /// Room mein doosre log typing kar rahe hain (expired pehle saaf).
  Set<String> typingUsers(String roomId) {
    final m = _typing[roomId];
    if (m == null || m.isEmpty) return const <String>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    m.removeWhere((_, exp) => exp < now);
    return m.keys.toSet();
  }

  /// Friend room ke ephemeral events (typing) — timeline se ALAG bhi chalta hai.
  void _applyFriendTyping(FriendRoom fr, List? ephemeral) {
    if (ephemeral == null) return;
    for (final e in ephemeral) {
      final m = e as Map<String, dynamic>;
      if (m['type'] == 'm.typing') _applyTyping(fr.roomId, m['content']);
    }
  }

  /// Apni typing bhejo — `on` false = "ruki" (ephemeral, best-effort).
  Future<void> setTyping(bool on, {String? roomId}) async {
    final s = session;
    if (s == null) return;
    await Api.mxTyping(s.hs, s.token, roomId ?? s.roomId, s.userId, on);
  }

  // app background/foreground flag — notification + read ka faisla isi se.
  void setBackground(bool b) {
    _background = b;
  }

  // app background -> sync pause (loop 300ms sleep), foreground -> foran wapas.
  void pause() {
    if (_paused) return;
    _paused = true;
    _presenceT?.cancel();
    _presenceT = null;
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    _startPresenceT();
    // loop agle iteration par foran sync kar lega (pause-sleep toota)
  }

  // ---------- connection monitor (foreground notif: Jaat WiFi connected/disconnected) ----------
  Timer? _connT;
  void _startConnMonitor() {
    _connT?.cancel();
    _connT = Timer.periodic(const Duration(seconds: 15), (_) => _checkConn());
  }
  Future<void> _checkConn() async {
    bool connected;
    try {
      // Router (192.168.20.1) JAAT WiFi ka AP hai — sirf isi network par reachable.
      await http.get(Uri.parse('http://192.168.20.1/')).timeout(const Duration(seconds: 3));
      connected = true;
    } catch (_) {
      connected = false;
    }
    updateFgStatus(connected);
  }

  // ---------- loop ----------
  void _start() {
    if (_running) return;
    _running = true;
    _loadCache();
    _fetchHistory();
    _startPresenceT();
    _startConnMonitor();
    _loop();
  }

  Future<void> _loop() async {
    while (_running) {
      final s = session;
      if (s == null) {
        await Future.delayed(const Duration(milliseconds: 300));
        continue;
      }
      if (_paused) {
        await Future.delayed(const Duration(milliseconds: 300));
        continue;
      }
      // main isolate actively syncing -> bg notifier isse aage nahi badhta.
      markMainHeartbeat();
      final q = <String, String>{
        'timeout': '30000',
        // admin room + saare friend rooms (naya friend aane par _extraRooms
        // badhta hai aur _since reset hota hai -> filter dobara banta hai).
        'filter': jsonEncode(Api.syncFilterFor(<String>[s.roomId, ..._extraRooms])),
      };
      // HAR sync par presence online set karo — Synapse ~5min baad presence ko
      // offline kar deta hai (set_presence sirf pehli sync par bhejne se user
      // kuch dair baad "offline" show hota tha). Har /sync (30s) par bhejne se
      // user hamesha online rehta hai jab tak app chal rahi hai.
      q['set_presence'] = 'online';
      // Request ke waqt ka since token — response aane tak session badal sakta
      // hai (dobara login), is liye alag rakha hai.
      final sinceTok = _since;
      if (sinceTok.isNotEmpty) {
        q['since'] = sinceTok;
      }
      try {
        final j = await Api.mxGetSync(s.hs, s.token, '/sync', q);
        // Beech mein session badal gaya to yeh response PURANE session ka hai —
        // uska next_batch naye session par lagane se naye messages skip ho jate
        // hain. Isliye poori tarah ignore.
        if (!identical(session, s)) continue;
        _since = (j['next_batch'] ?? sinceTok) as String;
        _applySync(j);
        _ensureJoined(j);
        consecFail.value = 0;
      } on MxError catch (e) {
        if (e.errcode == 'M_UNKNOWN_TOKEN') {
          // Naya account BANANA band (pehle _reRegister() chupke se chalta tha,
          // isliye user ko lagta tha chat chal rahi hai lekin msg kisi aur
          // account mein jate the). Loop roko, UI ko batao — user khud
          // "dobara login" dabaye to recoverSession() naya session banata hai.
          sessionExpired.value = true;
          _running = false;
          break;
        }
        if (e.errcode == 'M_LIMIT_EXCEEDED') {
          final ms = ((e.retryAfterMs ?? 2000).clamp(0, 10000)).toInt();
          await Future.delayed(Duration(milliseconds: ms));
          continue;
        }
        consecFail.value++;
        await Future.delayed(const Duration(seconds: 3));
      } catch (_) {
        consecFail.value++;
        await Future.delayed(const Duration(seconds: 3));
      }
    }
  }

  Future<bool> _reRegister() async {
    final ns = await Api.matrixRegister();
    if (ns != null) {
      await Api.saveSession(ns);
      attachSession(ns); // token/room reset
      return true;
    }
    return false;
  }

  /// User ke kehne par (session khatam hone ki warning ke baad) naya session.
  /// Khud-ba-khud kabhi nahi chalta — warna galti se naya account ban jata hai.
  Future<bool> recoverSession() async {
    final ok = await _reRegister();
    if (ok) sessionExpired.value = false;
    return ok;
  }

  Future<void> _ensureJoined(Map<String, dynamic> j) async {
    final s = session;
    if (s == null) return;
    final rooms = j['rooms'];
    if (rooms is! Map) return;
    final inv = rooms['invite'];
    final jn = rooms['join'];
    // Har invite room ko auto-join (admin DM + friend 1:1). Friend room -> register.
    if (inv is Map) {
      for (final rid in inv.keys) {
        final r = rid as String;
        if (jn is Map && jn[r] != null) continue; // already joined
        if (_deletedRooms.contains(r)) continue; // delete kiya hua chat wapas na aaye
        try {
          await Api.mxPost(s.hs, s.token, '/join/${Uri.encodeComponent(r)}', {});
          if (r == s.roomId) {
            _since = '';
          } else {
            // Invite_state ke sender par bharosa NAHI — join ke baad member list
            // se confirm karo ke room asli 1:1 hai (warna koi bhi invite bhej
            // kar apni ID friend list mein daal sakta hai).
            final members = await Api.mxRoomMembers(s.hs, s.token, r);
            final fid = friendIdFromMembers(members, s.userId);
            if (fid != null) {
              _registerFriendRoom(r, friendId: fid);
              _since = '';
            }
          }
        } catch (_) {}
      }
    }
  }

  // ---------- apply sync ----------
  void _applySync(Map<String, dynamic> j) {
    final s = session;
    if (s == null) return;
    final seeded = _seeded;
    // user chat SACH mein dekh raha hai (chat khula + app foreground). Background
    // mein chat khuli ho to nahi — notification aati hai, read NAHI hota.
    final userVisible = chatVisible.value && !_background;
    final rr = j['rooms']?['join']?[s.roomId];
    // receipts -> admin read (double-tick)
    final rc = rr?['ephemeral']?['events'];
    if (rc is List) {
      for (final e in rc) {
        final m = e as Map<String, dynamic>;
        if (m['type'] == 'm.receipt') _applyReceipt(m['content']);
        // typing — kaun likh raha hai (admin room)
        if (m['type'] == 'm.typing') _applyTyping(s.roomId, m['content']);
      }
    }
    // timeline
    final tl = rr?['timeline']?['events'];
    if (tl is List && tl.isNotEmpty) {
      _applyReactions(tl.whereType<Map<String, dynamic>>().toList());
      final list = List<ChatMsg>.from(msgs.value);
      bool changed = false;
      String? newest;
      String? notifBody;
      String? newestAdminId;
      final List<String> adminIds = [];
      for (final e in tl) {
        final m = _msgFromEvent(e as Map<String, dynamic>);
        if (m == null || m.id.isEmpty) continue;
        newest = m.id;
        if (_seenIds.contains(m.id)) continue;
        final mtxn = m.txn;
        if (mtxn != null && mtxn.isNotEmpty) {
          final pi = list.indexWhere((x) => x.txn == mtxn && x.id.startsWith('_local_'));
          if (pi >= 0) {
            list[pi] = m;
            _seenIds.add(m.id);
            _dbUpsert(m);
            changed = true;
            continue;
          }
        }
        list.add(m);
        _seenIds.add(m.id);
        _dbUpsert(m);
        changed = true;
        // admin (non-mine) reply -> notification body (chat khuli na ho to)
        if (!m.mine) {
          final b = m.c['body'];
          notifBody = (b is String && b.isNotEmpty) ? b : 'Naya message';
          newestAdminId = m.id;
          adminIds.add(m.id);
        }
      }
      if (changed) {
        list.sort((a, b) => a.ts.compareTo(b.ts));
        msgs.value = list;
        // chat SACH mein khuli + foreground -> message abhi read (badge 0 + seen)
        if (newest != null && userVisible) markRead(newest);
      }
      // seed ke baad, naya admin message AUR app background (kisi bhi screen par)
      // -> system notification. Foreground mein nahi (chat ya main page).
      // alreadyNotified: app restart ke baad purane message ki notification
      // dobara na aaye (warna ek hi message bar bar notify hota tha).
      if (changed &&
          notifBody != null &&
          _background &&
          seeded &&
          !alreadyNotified(newestAdminId ?? '')) {
        qrLog('MAIN notify id=${newestAdminId ?? ''}');
        showAdminReply(notifBody!);
      }
      // bg notifier watermark: main ne is batch ke SAB admin messages handle kiye.
      // Sirf newest mark karne se purana message bg loop mein "naya" ban kar
      // dobara notify hota tha (A → B → A → B loop).
      for (final id in adminIds) {
        markNotified(id);
      }
      if (newestAdminId != null && newestAdminId!.isNotEmpty) {
        markLastSeen(newestAdminId!);
      }
    }
    // presence events (task 1)
    final pj = j['presence']?['events'];
    if (pj is List) {
      for (final e in pj) {
        _applyPresenceEvent(e as Map<String, dynamic>);
      }
    }
    // m.direct — doosri taraf se banaye gaye DM rooms bhi list mein aayein.
    _applyDirectAccountData(j);
    // unread badge (task 6) — chat khula ho to hamesha 0
    final n = rr?['unread_notifications']?['notification_count'];
    if (n is num) {
      final nn = n.toInt();
      if (userVisible) {
        if (unread.value != 0) unread.value = 0;
      } else if (nn != unread.value) {
        unread.value = nn;
      }
    }
    // ---- friend rooms (Phase 2) ----
    // Har joined room jo admin room nahi -> FriendRoom. Timeline process karo.
    final join = j['rooms']?['join'];
    if (join is Map) {
      for (final rid in join.keys) {
        final r = rid as String;
        if (!shouldProcessJoinedRoomNow(
          roomId: r,
          adminRoomId: s.roomId,
          confirmedRoomIds: friendRooms.keys.toSet(),
        )) {
          // Unknown room: pehle members verify karo. Timeline abhi mat chalao —
          // group/public room har sync par purana message notify karta tha aur
          // _since reset kar deta tha (repeated notification loop).
          _verifyUnknownJoinedRoom(r);
          continue;
        }
        final fr = friendRooms[r];
        if (fr == null) continue;
        final frr = join[r];
        final tlMap = (frr is Map && frr['timeline'] is Map) ? frr['timeline'] as Map : null;
        final ftl = tlMap?['events'];
        List? ephemeral;
        if (frr is Map && frr['ephemeral'] is Map) {
          ephemeral = (frr['ephemeral'] as Map)['events'] as List?;
        }
        if (ftl is List && ftl.isNotEmpty) {
          _applyFriendTimeline(fr, ftl, ephemeral: ephemeral);
        } else {
          // ⚠️ Sirf typing wale sync mein timeline KHAALI hoti hai — pehle ye
          // branch sirf receipts process karti thi, is liye doosre user ka
          // "typing…" kabhi nahi dikhta tha. Ab typing yahan bhi lagti hai.
          if (ephemeral != null) _applyFriendReceipts(fr, ephemeral);
          if (ephemeral != null) _applyFriendTyping(fr, ephemeral);
        }
      }
    }
    // pehla /sync seed set -> iske baad naye admin messages par notif
    _seeded = true;
    firstSyncDone.value = true;
  }

  // kisi friend room ka timeline -> uski apni msgs list (dedupe via seenIds).
  void _applyFriendTimeline(FriendRoom fr, List tl, {List? ephemeral}) {
    if (ephemeral != null) {
      _applyFriendReceipts(fr, ephemeral);
      _applyFriendTyping(fr, ephemeral);
    }
    final list = List<ChatMsg>.from(fr.msgs.value);
    bool changed = false;
    String? notifBody;
    String? notifId;
    _applyReactions(tl.whereType<Map<String, dynamic>>().toList());
    for (final e in tl) {
      final m = _msgFromEvent(e as Map<String, dynamic>);
      if (m == null || m.id.isEmpty) continue;
      if (fr.seenIds.contains(m.id)) continue;
      final mtxn = m.txn;
      if (mtxn != null && mtxn.isNotEmpty) {
        final pi = list.indexWhere((x) => x.txn == mtxn && x.id.startsWith('_local_'));
        if (pi >= 0) {
          list[pi] = m;
          fr.seenIds.add(m.id);
          _dbUpsert(m, roomId: fr.roomId);
          _noteFriendActivity(fr, m);
          changed = true;
          continue;
        }
      }
      list.add(m);
      fr.seenIds.add(m.id);
      _dbUpsert(m, roomId: fr.roomId);
      _noteFriendActivity(fr, m);
      changed = true;
      if (!m.mine) {
        // Sirf tab unread badhao jab message readTs ke baad ka ho (naya ho) —
        // purane padhe hue messages dobara count na hon (back->return bug).
        if (m.ts > fr.readTs &&
            (activeFriendRoom.value != fr.roomId || _background)) fr.unread++;
        final b = m.c['body'];
        notifBody = (b is String && b.isNotEmpty) ? b : 'Naya message';
        notifId = m.id;
      }
    }
    if (changed) {
      list.sort((a, b) => a.ts.compareTo(b.ts));
      fr.msgs.value = list;
      _bumpFriends();
      _saveFriendRooms();
    }
    // Admin wali hi rule: naya friend message, seed ke baad, app background
    // aur us friend ki chat khuli na ho -> system notification. Reply usi
    // friend room me jata hai (roomId notification payload me hai).
    if (notifBody != null &&
        !alreadyNotified(notifId ?? '') &&
        shouldNotifyIncomingChat(
          mine: false,
          background: _background,
          seeded: _seeded,
          chatVisible: activeFriendRoom.value == fr.roomId,
        )) {
      markNotified(notifId ?? '');
      qrLog('FRIEND notify id=${notifId ?? ''}');
      showFriendReply(notifBody, fr.displayName, fr.roomId);
    }
  }

  // Har message (apna bhi) last-message preview aur time ko update karta hai —
  // iseelay "Chat shuru karein" kabhi sticky nahi rehta.
  void _noteFriendActivity(FriendRoom fr, ChatMsg m) {
    if (m.ts >= fr.lastTs) {
      fr.lastMsg = friendPreview(m.c);
      fr.lastTs = m.ts;
    }
  }

  void _applyFriendReceipts(FriendRoom fr, List events) {
    if (fr.friendId.isEmpty) return;
    for (final e in events) {
      if (e is! Map || e['type'] != 'm.receipt') continue;
      final content = e['content'];
      if (content is! Map) continue;
      for (final entry in content.entries) {
        final eventId = entry.key.toString();
        final r = entry.value;
        if (r is! Map) continue;
        final read = r['m.read'];
        if (read is! Map) continue;
        final info = read[fr.friendId];
        if (info is! Map || info['ts'] == null) continue;
        final ts = (info['ts'] as num).toInt();
        if (ts >= fr.readTs) {
          fr.readTs = ts;
          fr.readEventId = eventId;
          _bumpFriends();
        }
      }
    }
  }

  // naya friend room register -> filter widen + history load + _since reset.
  FriendRoom? _registerFriendRoom(String roomId, {String? friendId}) {
    // Admin room kabhi friend list me nahi aana chahiye — warna dost add/delete
    // ke chakkar mein admin chat bhi gayab/dup ho sakti hai.
    if (session == null ||
        _deletedRooms.contains(roomId) ||
        roomId == session!.roomId) {
      return null;
    }
    var fr = friendRooms[roomId];
    if (fr == null) {
      final fid = (friendId ?? '').trim();
      fr = FriendRoom(roomId, fid, nickname: fid.isEmpty ? '' : (_nicks[fid] ?? ''));
      friendRooms[roomId] = fr;
      if (!_extraRooms.contains(roomId)) _extraRooms.add(roomId);
      // Room doosri taraf se aaya ho to member list se asli friend nikalo.
      // Public/group room ya admin DM friend list me nahi jana chahiye.
      if (fid.isEmpty) _resolveFriendId(fr);
      _dedupeFriendRooms();
      _bumpFriends();
      _saveFriendRooms(); // fire-and-forget
      _since = ''; // naya room -> agla /sync naye filter se
      loadFriendCache(fr); // cached history foran dikhao (fire-and-forget)
      loadFriendHistory(roomId); // fire-and-forget
    } else if (friendId != null && friendId.isNotEmpty && fr.friendId.isEmpty) {
      fr.friendId = friendId;
      fr.nickname = _nicks[friendId] ?? '';
      _bumpFriends();
      _saveFriendRooms();
    }
    return fr;
  }

  /// Unknown room ke members se friend ID nikalo. Sirf 1:1 room rakho;
  /// group/public room ya admin DM ko friend chat mat banao.
  Future<void> _resolveFriendId(FriendRoom fr) async {
    final s = session;
    if (s == null) return;
    try {
      final members = await Api.mxRoomMembers(s.hs, s.token, fr.roomId);
      if (!friendRooms.containsKey(fr.roomId)) return;
      final fid = friendIdFromMembers(members, s.userId);
      if (fid == null) {
        if (fr.friendId.isEmpty) {
          friendRooms.remove(fr.roomId);
          _extraRooms.remove(fr.roomId);
          fr.dispose();
          _bumpFriends();
        }
        return;
      }
      if (fr.friendId != fid) {
        fr.friendId = fid;
        fr.nickname = _nicks[fid] ?? '';
        _dedupeFriendRooms();
        _bumpFriends();
        _saveFriendRooms();
      }
    } catch (_) {}
  }

  /// Joined room jiska friend ID abhi confirm nahi — pehle members dekho.
  /// Group/public/admin room ko friend list me mat lao aur _since reset mat
  /// karo. Isse purani events par bar-bar notification nahi aati.
  Future<void> _verifyUnknownJoinedRoom(String roomId) async {
    final s = session;
    if (s == null ||
        roomId == s.roomId ||
        _deletedRooms.contains(roomId) ||
        friendRooms.containsKey(roomId) ||
        _checkingRooms.contains(roomId)) {
      return;
    }
    _checkingRooms.add(roomId);
    try {
      final members = await Api.mxRoomMembers(s.hs, s.token, roomId);
      if (session == null ||
          friendRooms.containsKey(roomId) ||
          _deletedRooms.contains(roomId)) {
        return;
      }
      final fid = friendIdFromMembers(members, s.userId);
      if (fid == null) {
        // Public/group/admin room — is sync ke baad dobara mat uthao.
        _deletedRooms.add(roomId);
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.setString(_kDeletedRooms, jsonEncode(_deletedRooms.toList()));
        } catch (_) {}
        _bumpFriends();
      } else {
        _registerFriendRoom(roomId, friendId: fid);
      }
    } catch (_) {
      // Network fail — agli sync par dobara try hoga.
    } finally {
      _checkingRooms.remove(roomId);
    }
  }

  /// Same friend ke multiple rooms — sirf ek (sab se naya/active) dikhao.
  /// Baqi khali/purane rooms sync mein rehte hain par list se chhupe hote hain.
  void _dedupeFriendRooms() {
    final byFriend = <String, List<FriendRoom>>{};
    for (final fr in friendRooms.values) {
      final key = fr.friendId.isNotEmpty ? fr.friendId : fr.roomId;
      byFriend.putIfAbsent(key, () => []).add(fr);
    }
    for (final group in byFriend.values) {
      if (group.length < 2) {
        // Akela room kabhi duplicate nahi — stale `hidden:true` (purane
        // multi-room group ka non-primary) yahan clear karo, warna dost
        // list se ghayab rehta hai (SharedPreferences mein save rehta hai).
        group.first.hidden = false;
        continue;
      }
      // Pehle message count se sort kiya jata tha — history load aur naye
      // events se count badal kar visible room switch ho jati thi (flicker).
      final primary = pickPrimaryFriendRoom(group.map(
        (fr) => FriendRoomPick(
          roomId: fr.roomId,
          lastTs: fr.lastTs,
          messageCount: fr.msgs.value.length,
        ),
      ));
      for (final fr in group) {
        fr.hidden = fr.roomId != primary;
      }
    }
  }

  void _applyReceipt(dynamic content) {
    if (content is! Map) return;
    for (final eventId in content.keys) {
      final r = content[eventId];
      if (r is! Map) continue;
      final read = r['m.read'];
      // read = Map<userId, {ts, event_id}> — userId iterate karna zaroori
      if (read is Map) {
        for (final uid in read.keys) {
          if (uid.toString() != kAdmin) continue;
          final info = read[uid];
          if (info is Map && info['ts'] != null) {
            final ts = (info['ts'] as num).toInt();
            if (ts > adminReadTs.value) {
              adminReadTs.value = ts;
              adminReadEventId.value = eventId;
            }
          }
        }
      }
    }
  }

  void _applyPresenceEvent(Map<String, dynamic> m) {
    final c = m['content'];
    if (c is! Map) return;
    if (m['sender'] == kAdmin || c['user_id'] == kAdmin) {
      final last = (c['last_active_ago'] ?? 0) as num;
      adminLastActiveAgo.value = last.toInt();
      _setOnline(c['presence'] == 'online' || c['currently_active'] == true || last < 70000);
    } else {
      // Friend (user) ki presence — main screen chat button par count.
      final uid = (c['user_id'] ?? m['sender'] ?? '') as String;
      if (uid.isEmpty) return;
      final last = (c['last_active_ago'] ?? 0) as num;
      final on = c['presence'] == 'online' ||
          c['currently_active'] == true ||
          last < 70000;
      _friendSeen[uid] = on ? 0 : last.toInt();
      _recalcFriendsOnline();
    }
  }

  /// Online friends ka count nikaal ke `friendsOnline` set karta hai.
  void _recalcFriendsOnline() {
    // Jo room list se nikal gaye unka purana data saaf.
    final ids = friendRooms.values.map((f) => f.friendId).toSet();
    _friendSeen.removeWhere((k, _) => !ids.contains(k));
    var n = 0;
    for (final last in _friendSeen.values) {
      if (last < 70000) n++;
    }
    friendsOnline.value = n;
  }

  void _setOnline(bool on) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (on) {
      _cachedOnline = true;
      _cachedOnlineAt = now;
      adminOnline.value = true;
    } else {
      // grace 90s — last seen online ho to abhi bhi online dikhao (flapping)
      final grace = _cachedOnline && (now - _cachedOnlineAt) < 90000;
      if (!grace) {
        _cachedOnline = false;
        adminOnline.value = false;
      }
    }
  }

  ChatMsg? _msgFromEvent(Map<String, dynamic> e) {
    if (e['type'] != 'm.room.message') return null;
    final c = (e['content'] is Map)
        ? Map<String, dynamic>.from(e['content'] as Map)
        : <String, dynamic>{};
    final ts = (e['origin_server_ts'] ?? 0) as num;
    final u = e['unsigned'];
    final txn = (u is Map) ? (u['transaction_id'] as String?) : null;
    return ChatMsg((e['event_id'] ?? '') as String, ts.toInt(),
        (e['sender'] ?? '') == session?.userId, false, false, c, txn);
  }

  // ---------- history (/messages) ----------
  Future<void> _fetchHistory() async {
    final s = session;
    if (s == null) return;
    syncing.value = true;
    try {
      final j = await Api.mxGetMessages(s.hs, s.token, s.roomId, limit: 50);
      final chunk = (j['chunk'] as List? ?? []);
      final list = List<ChatMsg>.from(msgs.value);
      for (final e in chunk.reversed) {
        final m = _msgFromEvent(e as Map<String, dynamic>);
        if (m != null && m.id.isNotEmpty && !_seenIds.contains(m.id)) {
          list.add(m);
          _seenIds.add(m.id);
          _dbUpsert(m);
        }
      }
      list.sort((a, b) => a.ts.compareTo(b.ts));
      msgs.value = list;
      prevBatch.value = (j['start'] as String? ?? '');
      hasMore.value = chunk.length >= 50;
      histLoaded.value = true;
      histFailed.value = false;
      if (!_background && chatVisible.value && list.isNotEmpty) markRead(list.last.id);
    } catch (e) {
      histFailed.value = true;
    } finally {
      syncing.value = false;
    }
  }

  // pehli history fail -> retry button (service se fresh load).
  Future<void> reloadHistory() async {
    histFailed.value = false;
    histLoaded.value = false;
    await _fetchHistory();
  }

  Future<void> loadOlder() async {
    if (!hasMore.value || _loadingOlder || prevBatch.value.isEmpty) return;
    final s = session;
    if (s == null) return;
    _loadingOlder = true;
    try {
      final j = await Api.mxGetMessages(s.hs, s.token, s.roomId,
          from: prevBatch.value, limit: 50);
      final chunk = (j['chunk'] as List? ?? []);
      final list = List<ChatMsg>.from(msgs.value);
      for (final e in chunk.reversed) {
        final m = _msgFromEvent(e as Map<String, dynamic>);
        if (m != null && m.id.isNotEmpty && !_seenIds.contains(m.id)) {
          list.add(m);
          _seenIds.add(m.id);
          _dbUpsert(m);
        }
      }
      list.sort((a, b) => a.ts.compareTo(b.ts));
      msgs.value = list;
      prevBatch.value = (j['start'] as String? ?? prevBatch.value);
      hasMore.value = chunk.length >= 50;
    } catch (_) {} finally {
      _loadingOlder = false;
    }
  }

  // ---------- send ----------
  /// `reply` ho to Matrix m.in_reply_to + body mein quote prefix lagta hai.
  Future<void> sendText(String text, {String? roomId, ReplyRef? reply}) async {
    final body = text.trim();
    if (body.isEmpty) return;
    final s = session;
    if (s == null) return;
    // double-tap guard: same text 800ms ke andar dobara na jaye
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (body == _lastSentText && nowMs - _lastSentAt < 800) return;
    _lastSentText = body;
    _lastSentAt = nowMs;
    final txn = '${nowMs}_${_txnSeq++}';
    final localId = '_local_$txn';
    final content = <String, dynamic>{'msgtype': 'm.text', 'body': body};
    if (reply != null) {
      content['m.relates_to'] = replyRelatesTo(reply.eventId);
      content['body'] = '${replyBodyPrefix(reply)}$body';
    }
    _addLocal(ChatMsg(localId, nowMs, true, true, false, content, txn), roomId: roomId);
    try {
      final resp = await Api.mxPut(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(roomId ?? s.roomId)}/send/m.room.message/$txn',
          content);
      _resolveSent(localId, (resp['event_id'] ?? '') as String, roomId: roomId);
    } catch (_) {
      _resolvePending(localId, failed: true, roomId: roomId);
    }
  }

  // ---------- reactions (m.reaction / m.annotation) ----------
  /// eventId ke reactions — UI inhe ChatReaction bana leta hai.
  List<Map<String, dynamic>> reactionsOf(String eventId) {
    final m = _reactions[eventId];
    if (m == null || m.isEmpty) return const [];
    return [
      for (final e in m.entries)
        {'emoji': e.key, 'count': e.value.count, 'mine': e.value.mine},
    ];
  }

  /// Reaction toggle: mera hai to hatao, warna bhejo.
  Future<void> toggleReaction(
    String eventId,
    String emoji, {
    String? roomId,
  }) async {
    final s = session;
    if (s == null || eventId.isEmpty || emoji.isEmpty) return;
    final rid = roomId ?? s.roomId;
    final cur = _reactions.putIfAbsent(eventId, () => {});
    final mine = cur[emoji]?.mine ?? false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txn = '${nowMs}_${_txnSeq++}';
    if (mine) {
      cur.remove(emoji);
    } else {
      cur[emoji] = _ReactionCount(1, true);
    }
    reactionRev.value++;
    try {
      await Api.mxPut(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(rid)}/send/m.reaction/$txn', {
        'm.relates_to': {
          'rel_type': 'm.annotation',
          'event_id': eventId,
          'key': emoji,
        },
      });
    } catch (_) {
      // fail -> purani haalat wapas
      if (mine) {
        cur[emoji] = _ReactionCount(1, true);
      } else {
        cur.remove(emoji);
      }
      reactionRev.value++;
    }
  }

  /// Timeline ke m.reaction events se count + "mera" nikaalo.
  ///
  /// Har sync poll purana timeline dobara deta hai — isliye event_id yaad
  /// rakhte hain aur pehle se gine hue event ko dobara nahi ginte.
  void _applyReactions(List<Map<String, dynamic>> events) {
    var changed = false;
    final me = session?.userId;
    for (final e in events) {
      if (e['type'] != 'm.reaction') continue;
      final eid = (e['event_id'] ?? '').toString();
      if (eid.isNotEmpty && !_seenReactionIds.add(eid)) continue;
      final c = e['content'];
      if (c is! Map) continue;
      final rel = c['m.relates_to'];
      if (rel is! Map) continue;
      final target = (rel['event_id'] ?? '').toString();
      final key = (rel['key'] ?? '').toString();
      if (target.isEmpty || key.isEmpty) continue;
      final mine = me != null && e['sender'] == me;
      final bucket = _reactions.putIfAbsent(target, () => {});
      final cur = bucket[key];
      if (cur == null) {
        bucket[key] = _ReactionCount(1, mine);
      } else {
        cur.count++;
        cur.mine = cur.mine || mine;
      }
      changed = true;
    }
    if (changed) reactionRev.value++;
  }

  Future<void> sendContent(Map<String, dynamic> content,
      {String? roomId, ReplyRef? reply}) async {
    final s = session;
    if (s == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txn = '${nowMs}_${_txnSeq++}';
    final localId = '_local_$txn';
    // reply ho to content copy par relates_to + quote body lagao (original na badle)
    final out = reply == null
        ? content
        : <String, dynamic>{
            ...content,
            'm.relates_to': replyRelatesTo(reply.eventId),
            'body': '${replyBodyPrefix(reply)}${content['body'] ?? ''}',
          };
    _addLocal(ChatMsg(localId, nowMs, true, true, false, out, txn), roomId: roomId);
    try {
      final resp = await Api.mxPut(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(roomId ?? s.roomId)}/send/m.room.message/$txn', out);
      _resolveSent(localId, (resp['event_id'] ?? '') as String, roomId: roomId);
    } catch (_) {
      _resolvePending(localId, failed: true, roomId: roomId);
    }
  }

  // voice upload + send — waveform + 0-byte checks chat side par hain.
  Future<void> sendVoice(String path, int durMs, List<int> wave, {String? roomId}) async {
    final s = session;
    if (s == null) throw Exception('no session');
    final bytes = await File(path).readAsBytes();
    var w = wave.isEmpty ? _waveform(bytes) : List<int>.from(wave);
    if (w.length < 30) w = _waveform(bytes);
    if (w.length > 100) w = w.sublist(0, 100);
    final uri = await Api.mxUpload(s.hs, s.token, 'voice.m4a', 'audio/mp4', bytes);
    await sendContent({
      'msgtype': 'm.audio',
      'body': 'Voice message',
      'url': uri,
      'info': {'mimetype': 'audio/mp4', 'size': bytes.length, 'duration': durMs},
      'org.matrix.msc1767.audio': {'duration': durMs, 'waveform': w},
      'org.matrix.msc3245.voice': {},
    }, roomId: roomId);
    try {
      await File(path).delete();
    } catch (_) {}
  }

  void _addLocal(ChatMsg m, {String? roomId}) {
    final fr = roomId != null ? friendRooms[roomId] : null;
    final target = fr?.msgs ?? msgs;
    final list = List<ChatMsg>.from(target.value);
    list.add(m);
    list.sort((a, b) => a.ts.compareTo(b.ts));
    target.value = list;
    if (fr != null) {
      _noteFriendActivity(fr, m);
      _dedupeFriendRooms();
      _bumpFriends();
      _saveFriendRooms();
    }
  }

  void _resolveSent(String localId, String eid, {String? roomId}) {
    if (eid.isEmpty) {
      // Server ne event_id nahi diya — message ko failed mark karo, warna
      // spinner hamesha ghoomta rehta hai (user ko lagta hai ja raha hai).
      _resolvePending(localId, failed: true, roomId: roomId);
      return;
    }
    final fr = roomId != null ? friendRooms[roomId] : null;
    final target = fr?.msgs ?? msgs;
    final list = List<ChatMsg>.from(target.value);
    final i = list.indexWhere((x) => x.id == localId);
    if (i >= 0) {
      final m = list[i];
      list[i] = ChatMsg(eid, m.ts, true, false, false, m.c, m.txn);
      if (fr != null) {
        fr.seenIds.add(eid);
        fr.msgs.value = list;
        _bumpFriends();
        _saveFriendRooms();
      } else {
        _seenIds.add(eid);
        msgs.value = list;
        _dbUpsert(list[i]);
      }
    }
  }

  void _resolvePending(String localId, {required bool failed, String? roomId}) {
    final fr = roomId != null ? friendRooms[roomId] : null;
    final target = fr?.msgs ?? msgs;
    final list = List<ChatMsg>.from(target.value);
    final i = list.indexWhere((x) => x.id == localId);
    if (i >= 0) {
      final m = list[i];
      list[i] = ChatMsg(m.id, m.ts, true, false, failed, m.c, m.txn);
      target.value = list;
      if (fr != null) {
        _bumpFriends();
        _saveFriendRooms();
      }
    }
  }

  // ---------- read receipt (double-tick + badge 0) ----------
  Future<void> markRead(String eventId, {String? roomId}) async {
    if (roomId != null) {
      await markFriendRead(roomId, eventId: eventId);
      return;
    }
    if (eventId.isEmpty || eventId == _lastReadId) return;
    final s = session;
    if (s == null) return;
    // Session na ho to _lastReadId mat badlo — warna dobara login ke baad
    // pehla receipt "already sent" samajh kar chup-chaap gir jata hai.
    _lastReadId = eventId;
    try {
      await Api.mxPost(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(s.roomId)}/receipt/m.read/${Uri.encodeComponent(eventId)}', {});
      // m.fully_read — element/sync unread count ke liye bhi
      try {
        await Api.mxPost(s.hs, s.token, '/rooms/${Uri.encodeComponent(s.roomId)}/read_markers', {
          'm.fully_read': eventId,
          'm.read': eventId,
        });
      } catch (_) {}
      if (unread.value != 0) unread.value = 0;
      // ⭐ Read = bg notifier ke liye bhi "seen". Pehle yahan sirf Matrix
      // receipt jata tha — bg loop ka watermark/set waisa hi rehta tha, isliye
      // user ke PADHNE ke baad bhi wahi message 15s baad dobara notify hota tha.
      markNotified(eventId);
      String? newestAdminId;
      for (final m in msgs.value) {
        if (!m.mine) newestAdminId = m.id; // list ts ke hisaab se sorted hai
      }
      if (newestAdminId == eventId) markLastSeen(eventId);
    } catch (_) {
      // fail -> guard reset, agle naye message par dobara koshish
      if (_lastReadId == eventId) _lastReadId = '';
    }
  }

  // double-tick: admin ke m.read receipt jis event_id par hai, us tak ke saare
  // client messages ✓✓. Receipt ka event list mein na ho to timestamp fallback.
  bool isSeen(ChatMsg m, {String? roomId}) {
    if (roomId != null) {
      final fr = friendRooms[roomId];
      if (fr == null) return false;
      return seenByReceipt(
        eventId: m.id,
        ts: m.ts,
        readEventId: fr.readEventId,
        readTs: fr.readTs,
      );
    }
    if (adminReadEventId.value.isEmpty) return m.ts <= adminReadTs.value;
    final list = msgs.value;
    final ri = list.indexWhere((x) => x.id == adminReadEventId.value);
    if (ri >= 0) {
      final mi = list.indexWhere((x) => x.id == m.id);
      return mi >= 0 && mi <= ri;
    }
    return m.ts <= adminReadTs.value;
  }

  // ---------- friend chat (Phase 2) — public API ----------
  FriendRoom? getFriend(String roomId) => friendRooms[roomId];

  // Add button — naya friend room register karo. Same friend dobara add karne par
  // naya room nahi — pehle wala hi wapas diya jata hai (dedupe by friendId).
  FriendRoom? addFriendRoom(String roomId, {String friendId = ''}) {
    if (friendId.isNotEmpty) {
      for (final fr in friendRooms.values) {
        if (fr.friendId == friendId) {
          _dedupeFriendRooms();
          _bumpFriends();
          return fr;
        }
      }
    }
    // Re-add after delete: `mxFindOrCreateDm` purana DM (jo delete par /leave
    // hua tha) wapas de sakta hai. Wo roomId `_deletedRooms` mein hota hai
    // aur `_registerFriendRoom` null deta -> dost list mein nahi aata.
    // Isliye dobara add par roomId ko deleted set se nikaalo.
    if (_deletedRooms.remove(roomId)) {
      _extraRooms.remove(roomId);
      SharedPreferences.getInstance().then((sp) =>
          sp.setString(_kDeletedRooms, jsonEncode(_deletedRooms.toList())));
    }
    return _registerFriendRoom(roomId, friendId: friendId);
  }

  Future<void> markFriendRead(String roomId, {String eventId = ''}) async {
    final fr = friendRooms[roomId];
    if (fr == null) return;
    // Read marker update karo (sirf unread=0 nahi) — warna purane messages
    // dobara process ho ke unread wapas aa jaate hain (back->return bug).
    if (eventId.isNotEmpty) {
      final m = fr.msgs.value.indexWhere((x) => x.id == eventId);
      final ts = m >= 0 ? fr.msgs.value[m].ts : fr.lastTs;
      if (ts >= fr.readTs) {
        fr.readTs = ts;
        fr.readEventId = eventId;
      }
    }
    if (fr.unread != 0) {
      fr.unread = 0;
      _bumpFriends();
    }
    // Friend chat padh li -> us message ki notification dobara na aaye.
    markNotified(eventId);
    _saveFriendRooms();
    if (eventId.isEmpty) return;
    final s = session;
    if (s == null) return;
    try {
      await Api.mxPost(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(roomId)}/receipt/m.read/${Uri.encodeComponent(eventId)}', {});
      // fully_read bhi set karo (doosri device / sync unread count clear ho).
      try {
        await Api.mxPost(s.hs, s.token,
            '/rooms/${Uri.encodeComponent(roomId)}/read_markers',
            {'m.fully_read': eventId, 'm.read': eventId});
      } catch (_) {}
    } catch (_) {}
  }

  Future<void> loadFriendHistory(String roomId) async {
    final s = session;
    final fr = friendRooms[roomId];
    if (s == null || fr == null) return;
    try {
      final j = await Api.mxGetMessages(s.hs, s.token, roomId, limit: 50);
      final chunk = (j['chunk'] as List? ?? []);
      final list = List<ChatMsg>.from(fr.msgs.value);
      for (final e in chunk.reversed) {
        final m = _msgFromEvent(e as Map<String, dynamic>);
        if (m != null && m.id.isNotEmpty && !fr.seenIds.contains(m.id)) {
          list.add(m);
          fr.seenIds.add(m.id);
          _dbUpsert(m, roomId: roomId);
          _noteFriendActivity(fr, m);
        }
      }
      list.sort((a, b) => a.ts.compareTo(b.ts));
      fr.msgs.value = list;
      fr.prevBatch = (j['start'] as String? ?? '');
      fr.hasMore = chunk.length >= 50;
      fr.histLoaded = true;
      fr.histFailed = false;
      _dedupeFriendRooms();
      _bumpFriends();
      _saveFriendRooms();
    } catch (_) {
      fr.histFailed = true;
      _bumpFriends();
    }
  }

  Future<void> loadOlderFriend(String roomId) async {
    final s = session;
    final fr = friendRooms[roomId];
    if (s == null || fr == null || !fr.hasMore || fr.loadingOlder || fr.prevBatch.isEmpty) return;
    fr.loadingOlder = true;
    try {
      final j = await Api.mxGetMessages(s.hs, s.token, roomId, from: fr.prevBatch, limit: 50);
      final chunk = (j['chunk'] as List? ?? []);
      final list = List<ChatMsg>.from(fr.msgs.value);
      for (final e in chunk.reversed) {
        final m = _msgFromEvent(e as Map<String, dynamic>);
        if (m != null && m.id.isNotEmpty && !fr.seenIds.contains(m.id)) {
          list.add(m);
          fr.seenIds.add(m.id);
          _dbUpsert(m, roomId: roomId);
        }
      }
      list.sort((a, b) => a.ts.compareTo(b.ts));
      fr.msgs.value = list;
      fr.prevBatch = (j['start'] as String? ?? fr.prevBatch);
      fr.hasMore = chunk.length >= 50;
      _bumpFriends();
    } catch (_) {} finally {
      fr.loadingOlder = false;
    }
  }

  // dost ko text bhejo (friend room mein). Admin sendText se alag — roomId param.
  Future<void> sendToRoom(String roomId, String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    final s = session;
    final fr = friendRooms[roomId];
    if (s == null || fr == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final txn = '${nowMs}_${_txnSeq++}';
    final localId = '_local_$txn';
    final local = ChatMsg(localId, nowMs, true, true, false, {'msgtype': 'm.text', 'body': body}, txn);
    final list = List<ChatMsg>.from(fr.msgs.value);
    list.add(local);
    list.sort((a, b) => a.ts.compareTo(b.ts));
    fr.msgs.value = list;
    try {
      final resp = await Api.mxPut(s.hs, s.token,
          '/rooms/${Uri.encodeComponent(roomId)}/send/m.room.message/$txn',
          {'msgtype': 'm.text', 'body': body});
      final eid = (resp['event_id'] ?? '') as String;
      if (eid.isNotEmpty) {
        final l2 = List<ChatMsg>.from(fr.msgs.value);
        final i = l2.indexWhere((x) => x.id == localId);
        if (i >= 0) {
          final m = l2[i];
          l2[i] = ChatMsg(eid, m.ts, true, false, false, m.c, m.txn);
          fr.seenIds.add(eid);
          l2.sort((a, b) => a.ts.compareTo(b.ts));
          fr.msgs.value = l2;
        }
      }
    } catch (_) {
      final l2 = List<ChatMsg>.from(fr.msgs.value);
      final i = l2.indexWhere((x) => x.id == localId);
      if (i >= 0) {
        final m = l2[i];
        l2[i] = ChatMsg(m.id, m.ts, true, false, true, m.c, m.txn);
        l2.sort((a, b) => a.ts.compareTo(b.ts));
        fr.msgs.value = l2;
      }
    }
  }

  // ---------- presence (task 1) ----------
  void _startPresenceT() {
    _presenceT?.cancel();
    _fetchPresence();
    _presenceT = Timer.periodic(const Duration(seconds: 15), (_) => _fetchPresence());
  }

  Future<void> _fetchPresence() async {
    final s = session;
    if (s == null) return;
    try {
      final j = await Api.mxGet(s.hs, s.token, '/presence/${Uri.encodeComponent(kAdmin)}/status');
      final last = (j['last_active_ago'] ?? 0) as num;
      adminLastActiveAgo.value = last.toInt();
      _setOnline(j['presence'] == 'online' || j['currently_active'] == true || last < 70000);
    } catch (_) {}
    // Friend chat khuli ho to uski bhi presence (header "last seen" ke liye).
    final rid = activeFriendRoom.value;
    final fr = rid.isEmpty ? null : friendRooms[rid];
    if (fr != null && fr.friendId.isNotEmpty) {
      try {
        final j = await Api.mxGet(
            s.hs, s.token, '/presence/${Uri.encodeComponent(fr.friendId)}/status');
        final last = (j['last_active_ago'] ?? 0) as num;
        friendLastActiveAgo.value = last.toInt();
        friendOnline.value = j['presence'] == 'online' ||
            j['currently_active'] == true ||
            last < 70000;
        _friendSeen[fr.friendId] = friendOnline.value ? 0 : last.toInt();
      } catch (_) {}
    } else {
      friendOnline.value = false;
      friendLastActiveAgo.value = 0;
    }
    // Baqi friends ki presence (max 6) — main screen ke chat button par
    // "N online" dikhane ke liye. Parallel requests, warna 15s ka cycle ruk jata.
    final others = friendRooms.values
        .where((f) => f.friendId.isNotEmpty && f.friendId != fr?.friendId)
        .take(6)
        .toList();
    if (others.isNotEmpty) {
      await Future.wait(others.map((f) async {
        try {
          final j = await Api.mxGet(s.hs, s.token,
              '/presence/${Uri.encodeComponent(f.friendId)}/status');
          final last = (j['last_active_ago'] ?? 0) as num;
          final on = j['presence'] == 'online' ||
              j['currently_active'] == true ||
              last < 70000;
          _friendSeen[f.friendId] = on ? 0 : last.toInt();
        } catch (_) {}
      }));
      _recalcFriendsOnline();
    }
  }

  // ---------- local DB cache (sqflite) ----------
  Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(p.join(dir, 'jaat_msgs.db'), version: 2,
        onCreate: (db, v) {
      db.execute('CREATE TABLE msgs('
          'event_id TEXT PRIMARY KEY,'
          'ts INTEGER, mine INTEGER, pending INTEGER, fail INTEGER,'
          'content TEXT, txn TEXT, room_id TEXT)');
      db.execute('CREATE INDEX idx_msgs_room ON msgs(room_id, ts)');
    }, onUpgrade: (db, oldV, newV) async {
      if (oldV < 2) {
        try {
          await db.execute('ALTER TABLE msgs ADD COLUMN room_id TEXT');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_msgs_room ON msgs(room_id, ts)');
        } catch (_) {}
      }
    });
    return _db!;
  }

  // Admin room ki cached messages load karo (room filter — stale cache fix).
  Future<void> _loadCache() async {
    final roomId = session?.roomId ?? '';
    if (roomId.isEmpty) return;
    try {
      final db = await _getDb();
      final rows = await db.query('msgs',
          where: 'room_id = ?', whereArgs: [roomId], orderBy: 'ts ASC');
      final list = <ChatMsg>[];
      for (final r in rows) {
        try {
          final c = jsonDecode(r['content'] as String) as Map<String, dynamic>;
          final m = ChatMsg(
              r['event_id'] as String,
              (r['ts'] ?? 0) as int,
              (r['mine'] ?? 0) == 1,
              (r['pending'] ?? 0) == 1,
              (r['fail'] ?? 0) == 1,
              c,
              r['txn'] as String?);
          list.add(m);
          _seenIds.add(m.id);
        } catch (_) {}
      }
      if (list.isNotEmpty) {
        list.sort((a, b) => a.ts.compareTo(b.ts));
        msgs.value = list;
      }
    } catch (_) {}
  }

  // Friend room ki cached messages load karo.
  Future<void> loadFriendCache(FriendRoom fr) async {
    if (fr.roomId.isEmpty) return;
    try {
      final db = await _getDb();
      final rows = await db.query('msgs',
          where: 'room_id = ?', whereArgs: [fr.roomId], orderBy: 'ts ASC');
      final list = <ChatMsg>[];
      for (final r in rows) {
        try {
          final c = jsonDecode(r['content'] as String) as Map<String, dynamic>;
          final m = ChatMsg(
              r['event_id'] as String,
              (r['ts'] ?? 0) as int,
              (r['mine'] ?? 0) == 1,
              (r['pending'] ?? 0) == 1,
              (r['fail'] ?? 0) == 1,
              c,
              r['txn'] as String?);
          list.add(m);
          fr.seenIds.add(m.id);
        } catch (_) {}
      }
      if (list.isNotEmpty && fr.msgs.value.isEmpty) {
        list.sort((a, b) => a.ts.compareTo(b.ts));
        fr.msgs.value = list;
      }
    } catch (_) {}
  }

  Future<void> _dbUpsert(ChatMsg m, {String roomId = ''}) async {
    if (m.id.startsWith('_local_')) return; // pending transient — cache nahi
    final rid = roomId.isEmpty ? (session?.roomId ?? '') : roomId;
    if (rid.isEmpty) return;
    try {
      final db = await _getDb();
      await db.insert(
          'msgs',
          {
            'event_id': m.id,
            'ts': m.ts,
            'mine': m.mine ? 1 : 0,
            'pending': m.pending ? 1 : 0,
            'fail': m.fail ? 1 : 0,
            'content': jsonEncode(m.c),
            'txn': m.txn,
            'room_id': rid,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {}
  }

  List<int> _waveform(List<int> bytes) {
    // coarse 30-bar approximation from PCM-ish byte variance (fallback)
    final out = <int>[];
    final n = 30;
    if (bytes.isEmpty) return List.filled(n, 20);
    for (var i = 0; i < n; i++) {
      final start = (bytes.length * i / n).floor();
      final end = (bytes.length * (i + 1) / n).floor().clamp(start + 1, bytes.length);
      var sum = 0;
      var cnt = 0;
      for (var j = start; j < end; j++) {
        sum += bytes[j].abs();
        cnt++;
      }
      final avg = cnt > 0 ? sum / cnt : 0;
      out.add((avg / 255 * 1024).clamp(20, 1024).toInt());
    }
    return out;
  }
}

/// Ek reaction ka count + kya wo mera hai (sync_service ke andar hi rehta hai).
class _ReactionCount {
  int count;
  bool mine;
  _ReactionCount(this.count, this.mine);
}
