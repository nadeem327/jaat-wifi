import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'build_info.dart';
import 'app_info_dialog.dart';
import 'chat_list_screen.dart';
import 'chat_screen.dart';
import 'free_banner.dart';
import 'friend_add.dart';
import 'location_reporter.dart';
import 'remediation_screen.dart';
import 'sync_service.dart';
import 'theme.dart';
import 'ui_state.dart';
import 'update_installer.dart';
import 'update_progress.dart';
import 'watch_screen.dart';
import 'ui/theme/app_colors.dart';
import 'ui/widgets/app_splash.dart';
import 'ui/widgets/cookie_avatar.dart';
import 'ui/widgets/m3_card.dart';
import 'ui/widgets/settle_line.dart';
import 'ui/widgets/theme_sheet.dart';
import 'ui/widgets/wavy_ring.dart';

/// Server name field URL-encoded aata hai (e.g. "Nadeem%27sPhone").
/// Display sirf decode karta hai; raw data/API untouched.
String displayName(String? raw) {
  var s = raw?.trim() ?? '';
  if (s.isEmpty) return '';
  // Server kabhi single (%27), kabhi double (%2527) encode bhejta hai.
  // Tab tak decode karo jab tak value stable na ho (max 3 pass, bounded).
  for (var i = 0; i < 3; i++) {
    try {
      final d = Uri.decodeComponent(s);
      if (d == s) break;
      s = d;
    } catch (_) {
      // Malformed escape par raw text hi dikhayein, crash nahi.
      break;
    }
  }
  return s;
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  String? _mac, _key;
  String? _err; // login/boot error — dikhana zaroori (chhupana nahi)
  AppData? _data;
  List<AlertItem> _alerts = [];
  MatrixSession? _mx;
  // Bottom nav: 0 Home · 1 Add Friend · 2 Chats · 3 Info
  int _tab = 0;
  String? _myAvatarMxc; // Home tab ka icon (apni profile picture)
  // Online/last-seen + badge ab SyncService se aate hain (global sync loop).
  String _chatStatus = ''; // "" | online | last seen · X
  bool _online = false;
  int _badge = 0;
  UpdateInfo? _upd;
  bool _apkReady = false; // is version ka APK cache mein already downloaded
  static const _updateChannel = MethodChannel('com.jaat.wifi/update');
  bool _updating = false;
  double _updateProgress = 0; // 0..1; 0 bhi indeterminate ka signal hai
  int _updateBytes = 0;
  int _updateTotal = 0; // <=0 = server ne Content-Length nahi bheja
  String? _updateError;
  bool _loading = true;
  // Splash min-time guard — splash kam se kam ~1s dikhe (Battery-Guru feel).
  final DateTime _bootStart = DateTime.now();

  Timer? _infoT, _alertsT, _updT, _sigT;
  // Free 500MB: active/collect ke baad 2s poll, warna 5s (C2).
  int _infoPeriod = 5;
  bool _justCollected = false;
  // Server na pahunchne par "WiFi se connect karein" (C3).
  int _netFails = 0;
  DateTime? _lastSync; // aakhri successful info
  int _silentTry = 0; // freeActive + conn!=free par khamosh freecollect
  DateTime? _freeBadSince;
  Timer? _silentT;
  bool _netDown = false;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  final List<Timer> _timers = [];
  // live signal (dBm) — sirf signal+bars widget update hota hai (ValueListenableBuilder),
  // poori screen rebuild nahi hoti. Server ka /info sig fresh deta hai (liveloop ~2s).
  final _sigN = ValueNotifier<_SigInfo?>(null);
  // Free/conn live: sirf banner+pies rebuild hon (poori screen nahi).
  final ValueNotifier<AppData?> _liveN = ValueNotifier<AppData?>(null);
  // SyncService notifiers — setState se UI sync (unread/presence).
  final List<ValueNotifier> _svcListens = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchWifi(); // C3: WiFi badalne par re-login
    _bindSync();
    _boot();
  }

  void _bindSync() {
    final svc = SyncService.I;
    for (final n in [
      svc.unread,
      svc.adminOnline,
      svc.adminLastActiveAgo,
      svc.friendsOnline,
    ]) {
      n.addListener(_onSync);
      _svcListens.add(n);
    }
  }

  void _onSync() {
    if (!mounted) return;
    final svc = SyncService.I;
    final on = svc.adminOnline.value;
    final last = svc.adminLastActiveAgo.value;
    final fo = svc.friendsOnline.value; // kitne users online
    setState(() {
      _badge = svc.unread.value;
      // Ring/dot ka rang: admin ya koi friend online ho to green.
      _online = on || fo > 0;
      // Admin ki last seen hamesha neeche fallback rehti hai.
      if (on && fo > 0) {
        _chatStatus = 'Admin + $fo online';
      } else if (on) {
        _chatStatus = 'Admin online';
      } else if (fo > 0) {
        _chatStatus = '$fo online';
      } else {
        _chatStatus = last > 0 ? 'last seen · ${agoLabel(last)} ago' : 'last seen';
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final n in _svcListens) {
      n.removeListener(_onSync);
    }
    for (final t in _timers) {
      t.cancel();
    }
    _connSub?.cancel();
    LocationReporter.instance.stop();
    _sigN.dispose();
    _liveN.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      SyncService.I.setBackground(false);
      _pollInfo();
      _pollUpdate();
      SyncService.I.resume(); // sync loop foran wapas (task 0)
      _pollSig(); // signal foran (task 7)
      _ensureSigTimer(); // signal timer restart (task 7)
      unawaited(LocationReporter.instance.refreshNow()); // radar par naya point
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      SyncService.I.setBackground(true);
      // sync loop background mein CHALTA rahe (foreground service process zinda
      // rakhta hai) — isliye pause() NAHI. Sirf signal timer roko (battery).
      _sigT?.cancel(); // signal timer background mein roko (task 7)
    }
  }

  Future<void> _boot() async {
    final sp = await SharedPreferences.getInstance();
    _mac = sp.getString('mac');
    _key = sp.getString('key');
    final r = await Api.login();
    if (!mounted) return;
    if (r.error != null) {
      setState(() {
        _loading = false;
        _err = r.error;
      });
      return;
    }
    _err = null;
    _mac = r.mac;
    _key = r.key;
    await sp.setString('mac', _mac ?? '');
    await sp.setString('key', _key ?? '');
    // Splash min-time guard (~1s) — taake entrance animation mukammal dikhe
    // (login jaldi bhi ho to splash abruptly na kate).
    final elapsed = DateTime.now().difference(_bootStart);
    const minSplash = Duration(milliseconds: 1000);
    if (elapsed < minSplash) {
      await Future.delayed(minSplash - elapsed);
    }
    if (!mounted) return;
    setState(() {
      _data = r.data;
      _loading = false;
    });
    _sigN.value = _SigInfo(r.data?.sig, r.data?.band);
    _startTimers();
    _warmupMatrix();
  }

  void _startTimers() {
    void add(Timer t) => _timers.add(t);
    _retimer();
    // live signal (task 7): OTA app jaisa — /app?action=info se sig+band, 4s par
    // (OTA app 5s karta hai, "3-5s" requirement ke andar). Background mein roko.
    _ensureSigTimer();
    _alertsT =
        Timer.periodic(const Duration(seconds: 30), (_) => _pollAlerts());
    add(_alertsT!);
    _updT = Timer.periodic(const Duration(minutes: 30), (_) => _pollUpdate());
    add(_updT!);
    _pollAlerts();
    _pollUpdate();
    // Location -> radar: pehla point foran, phir har 3 min (FGS process zinda rakhta hai).
    unawaited(LocationReporter.instance.start(_mac, _key));
  }

  // Free active ya abhi collect hua -> 2s poll, warna 5s (C2).
  void _retimer() {
    final f = _data?.free;
    final st = (f?['st'] ?? 'none') as String;
    final used = ((f?['used'] ?? 0) as num).toDouble();
    final limit = ((f?['limit'] ?? 524288000) as num).toDouble();
    final freeActive = st == 'active';
    final heavy = limit > 0 && (used / limit) >= 0.8;
    var secs = (freeActive || _justCollected || heavy || _data?.conn == 'splash') ? 2 : 5;
    // error par backoff (max 15s) — timer kabhi rukta nahi
    if (_netFails > 0) { secs = 5 * _netFails; if (secs > 15) secs = 15; }
    if (_infoT != null && _infoT!.isActive && _infoPeriod == secs) return;
    _infoPeriod = secs;
    _infoT?.cancel();
    _infoT = Timer.periodic(Duration(seconds: secs), (_) => _pollInfo());
    _timers.add(_infoT!);
  }

  // WiFi badalne par dobara login (MAC badal sakta hai) — C3.
  void _watchWifi() {
    final c = Connectivity();
    c.checkConnectivity().then(_onConnChange);
    _connSub = c.onConnectivityChanged.listen(_onConnChange);
  }

  Future<void> _onConnChange(List<ConnectivityResult> r) async {
    if (!mounted) return;
    final hasWifi = r.contains(ConnectivityResult.wifi) ||
        r.contains(ConnectivityResult.ethernet);
    if (!hasWifi) return;
    if (_mac == null || _key == null) return;
    final lr = await Api.login();
    if (!mounted || lr.mac == null) return;
    if (lr.mac != _mac) {
      _mac = lr.mac;
      _key = lr.key;
      final sp = await SharedPreferences.getInstance();
      await sp.setString('mac', _mac ?? '');
      await sp.setString('key', _key ?? '');
      _justCollected = false;
      _netDown = false;
      _netFails = 0;
      await _pollInfo();
      _retimer();
    }
  }

  // signal timer — agar chala nahi raha to shuru karo (resume par bhi).
  void _ensureSigTimer() {
    if (_sigT != null && _sigT!.isActive) return;
    _sigT = Timer.periodic(const Duration(seconds: 4), (_) => _pollSig());
    _timers.add(_sigT!);
  }

  Future<void> _warmupMatrix() async {
    if (_mx != null) return;
    // cached session reuse — har launch par fresh matrixRegister nahi.
    // Sirf M_UNKNOWN_TOKEN par re-register hota hai (sync_service).
    var s = await Api.cachedSession();
    // Purani cached session mein fid nahi hota (FID feature se pehle). Ek dafa
    // fresh register karke fid bhar lo — router CGI ab response mein deta hai.
    if (s != null && s.fid.isEmpty) {
      final fresh = await Api.matrixRegister();
      if (fresh != null && fresh.fid.isNotEmpty) {
        s = fresh;
        await Api.saveSession(s);
      }
    }
    if (s == null) {
      s = await Api.matrixRegister();
      if (s != null) await Api.saveSession(s);
    }
    if (s != null && mounted) {
      setState(() => _mx = s);
      // global sync loop yahin se shuru — home + chat dono isse sunte hain (task 0).
      SyncService.I.attachSession(s);
      _loadMyAvatar(s);
    }
  }

  /// Apni profile picture (Home tab icon ke liye).
  Future<void> _loadMyAvatar(MatrixSession s) async {
    final p = await Api.mxProfile(s.hs, s.token, s.userId);
    final av = (p['avatar_url'] ?? '') as String;
    if (mounted && av.startsWith('mxc://')) {
      setState(() => _myAvatarMxc = av);
    }
  }

  Future<void> _pollInfo() async {
    if (_mac == null || _key == null) return;
    final d = await Api.info(_mac!, _key!);
    if (d != null && mounted) {
      _netFails = 0;
      _lastSync = DateTime.now();
      if (_netDown) _netDown = false;
      setState(() => _data = d);
      _liveN.value = d;
      // signal notifier ko bhi fresh rakho (1.5s poll fail ho to fallback)
      _sigN.value = _SigInfo(d.sig, d.band);
      _retimer(); // free active -> 2s (C2)
      _maybeSilentCollect(d);
    } else if (mounted) {
      _netFails++;
      if (_netFails >= 3 && !_netDown) {
        _netDown = true;
        setState(() {});
      }
    }
  }

  // sirf signal fetch (task 7) — poori _data setState NAHI, sirf _sigN update.
  // Fail ho to purani value mat atkao — "—" (null) dikhao, agle tick par retry.
  Future<void> _pollSig() async {
    if (_mac == null || _key == null) return;
    try {
      final d = await Api.info(_mac!, _key!);
      if (d != null && mounted) {
        _sigN.value = _SigInfo(d.sig, d.band);
      } else if (mounted) {
        _sigN.value = _SigInfo(null, null); // fail -> "—"
      }
    } catch (_) {
      if (mounted) _sigN.value = _SigInfo(null, null); // fail -> "—"
    }
  }

  Future<void> _pollAlerts() async {
    if (_mac == null || _key == null) return;
    final a = await Api.alerts(_mac!, _key!);
    if (mounted) setState(() => _alerts = a);
  }

  Future<void> _pollUpdate() async {
    int cur = 0;
    String? abi;
    try {
      final v = await _updateChannel.invokeMethod<int>('getVersionCode');
      if (v != null && v > 0) cur = v;
      abi = await _updateChannel.invokeMethod<String>('getAbi');
    } catch (_) {
      // Channel unavailable (tests / old build) -> universal fallback.
    }
    final u = await Api.checkUpdate(cur, abi: abi);
    if (!mounted) return;
    final show = u != null && u.ver > cur;
    final ready = (u != null && u.ver > cur)
        ? await _cachedApkReady(u.ver)
        : false;
    if (!show) await _cleanStaleUpdateApks();
    if (!mounted) return;
    // Server latest bhejta hai; sirf tab dikhao jab installed se upar ho.
    setState(() {
      _upd = show ? u : null;
      _apkReady = ready;
    });
  }

  Future<bool> _cachedApkReady(int ver) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/${cachedApkName(ver)}');
      return shouldReuseDownloadedApk(f.existsSync(), f.lengthSync());
    } catch (_) {
      return false;
    }
  }

  Future<void> _cleanStaleUpdateApks() async {
    try {
      final dir = await getTemporaryDirectory();
      for (final f in dir.listSync()) {
        final name = f.path.split(Platform.pathSeparator).last;
        if (isCachedApkName(name)) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> _downloadUpdate(UpdateInfo u) async {
    if (_updating) return;
    setState(() {
      _updating = true;
      _updateProgress = 0;
      _updateBytes = 0;
      _updateTotal = 0;
      _updateError = null;
    });
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${cachedApkName(u.ver)}');
      final exists = file.existsSync();
      final oldLen = exists ? file.lengthSync() : 0;

      if (shouldReuseDownloadedApk(exists, oldLen)) {
        // Installer fail ho gaya tha — 38 MB dobara download mat karo.
        if (mounted) {
          setState(() {
            _updateBytes = oldLen;
            _updateTotal = oldLen;
            _updateProgress = 1;
          });
        }
      } else {
        final client = http.Client();
        try {
          final req = http.Request('GET', Uri.parse(u.url));
          final resp = await client.send(req).timeout(const Duration(seconds: 30));
          if (resp.statusCode != 200) {
            throw 'Download fail: HTTP ${resp.statusCode}';
          }
          final total = resp.contentLength ?? 0;
          _updateTotal = total > 0 ? total : 0;
          // 38 MB APK ko RAM (List<int>) mein jama karne ke bajaye seedha disk
          // par stream karo — kam RAM par 2-3 download ek saath OOM kar jate the.
          final sink = file.openWrite();
          try {
            await for (final chunk in resp.stream) {
              sink.add(chunk);
              _updateBytes += chunk.length;
              if (mounted) {
                setState(() {
                  final p = downloadProgress(_updateBytes, _updateTotal);
                  if (p != null) _updateProgress = p;
                });
              }
            }
            await sink.flush();
          } finally {
            await sink.close();
          }
          // Adhoora download (net toota) — aadhi APK ko "cached" samajh kar
          // dobara install na karna; file hata do taake agli baar poora download ho.
          if (total > 0 && _updateBytes < total) {
            try {
              await file.delete();
            } catch (_) {}
            throw 'Download adhoora: $_updateBytes/$total bytes';
          }
        } finally {
          client.close();
        }
        if (!mounted) return;
        setState(() => _updateProgress = 1);
      }

      // Native plugin true/false (bool) return karta hai — int? me cast nahi.
      final opened = await openApkForInstall(_updateChannel, file.path);
      if (!opened) {
        throw 'Install unknown apps abhi allow nahi hai. Settings mein allow karein, phir Install dobara dabayein — APK dobara download nahi hogi.';
      }
      // IMPORTANT: APK ko tab tak mat hatao jab tak installer usay read na kar le.
      // startActivity() sirf resolver launch karta hai; package installer baad me
      // file provider se APK padhta hai. Pehle yahan delete karne se
      // "Can't install app / problem with the app file" error aata tha.
      // File agle app-start par tab delete hogi jab update available na ho
      // (_cleanStaleUpdateApks).
      if (mounted) setState(() => _apkReady = true);
    } catch (e) {
      if (mounted) setState(() => _updateError = '$e');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _installCached(UpdateInfo u) async {
    if (_updating) return;
    setState(() {
      _updating = true;
      _updateProgress = 1;
      _updateError = null;
    });
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${cachedApkName(u.ver)}');
      final exists = file.existsSync();
      final len = exists ? file.lengthSync() : 0;
      if (!shouldReuseDownloadedApk(exists, len)) {
        if (!mounted) return;
        setState(() => _apkReady = false);
        return;
      }
      final opened = await openApkForInstall(_updateChannel, file.path);
      if (!opened) {
        throw 'Install unknown apps allow karein, phir Install dobara dabayein.';
      }
      // APK yahin rehne do — installer ko baad me file provider se read karni hai.
      if (mounted) setState(() => _apkReady = true);
    } catch (e) {
      if (mounted) setState(() => _updateError = '$e');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Home ka content _homeTab() mein hai (loading/error/splash bhi wahin).
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(child: _tabBody()),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        backgroundColor: cs.surfaceContainer,
        indicatorColor: cs.primaryContainer,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: _homeTabIcon(cs),
            selectedIcon: _homeTabIcon(cs, selected: true),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_add_alt_1_rounded,
                color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.person_add_alt_1_rounded, color: cs.primary),
            label: 'Add Friend',
          ),
          NavigationDestination(
            icon: _chatTabIcon(cs, svcUnread()),
            selectedIcon: _chatTabIcon(cs, svcUnread(), selected: true),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.info_outline_rounded, color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.info_outline_rounded, color: cs.primary),
            label: 'Info',
          ),
        ],
      ),
    );
  }

  int svcUnread() => SyncService.I.unread.value;

  /// Home tab icon — apni profile picture (na ho to home icon).
  Widget _homeTabIcon(ColorScheme cs, {bool selected = false}) {
    final url = _myAvatarMxc;
    final thumb = (url == null || _mx == null)
        ? null
        : Api.mxAvatarThumbnailUrl(_mx!.hs, url, size: 48);
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    if (thumb == null) {
      return Icon(selected ? Icons.home_rounded : Icons.home_outlined,
          color: color);
    }
    return ClipOval(
      child: Image.network(thumb,
          width: 24,
          height: 24,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              Icon(Icons.home_rounded, color: color, size: 24)),
    );
  }

  Widget _chatTabIcon(ColorScheme cs, int unread, {bool selected = false}) {
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    final icon = Icon(
        selected ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded,
        color: color);
    if (unread <= 0) return icon;
    return Badge.count(
      count: unread > 9 ? 9 : unread,
      backgroundColor: cs.error,
      child: icon,
    );
  }

  Widget _tabBody() {
    switch (_tab) {
      case 1:
        return _addFriendTab();
      case 2:
        return _chatsTab();
      case 3:
        return _infoTab();
      default:
        return _homeTab();
    }
  }

  Widget _homeTab() {
    final cs = Theme.of(context).colorScheme;
    // Splash → main cross-fade (AnimatedSwitcher + FadeTransition),
    // pattern: chat_screen.dart. _error bhi isi ke through.
    final Widget child;
    if (_loading) {
      child = const AppSplash(key: ValueKey('splash'));
    } else if (_err != null) {
      child = Center(
        key: const ValueKey('error'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: _errorView(_err!),
        ),
      );
    } else {
      child = Align(
        key: const ValueKey('content'),
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: _content(),
        ),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: child,
    );
  }

  /// Add Friend tab — wahi dialog jo Chats hub se khulta hai.
  Widget _addFriendTab() {
    final cs = Theme.of(context).colorScheme;
    final s = _mx;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: .5),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.person_add_alt_1_rounded,
                    size: 34, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: 16),
              Text('Dost add karein',
                  style: jsty(
                      size: 18, weight: FontWeight.w800, color: cs.onSurface)),
              const SizedBox(height: 6),
              Text(
                'Dost ki Personal ID daalein — wohi ID jo Info tab mein hai. '
                'Dono log isi Jaat WiFi par hone chahiye.',
                textAlign: TextAlign.center,
                style: jsty(size: 12.5, color: cs.onSurfaceVariant, height: 1.5),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: s == null
                      ? () {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text('Chat register ho raha hai...')));
                          _warmupMatrix();
                        }
                      : () => _addFriendFromTab(s),
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: Text(s == null ? 'Register ho raha hai...' : 'ID se add karein',
                      style: jsty(size: 14, weight: FontWeight.w700)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addFriendFromTab(MatrixSession s) async {
    final fr = await showAddFriendDialog(
        context: context, session: s, sync: SyncService.I);
    if (fr != null && mounted) {
      setState(() => _tab = 2); // add hone ke baad Chats khul jaye
    }
  }

  /// Chats tab — Chats hub (admin pinned + friend list).
  Widget _chatsTab() {
    final s = _mx;
    if (s == null) {
      final cs = Theme.of(context).colorScheme;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: cs.primary),
            const SizedBox(height: 12),
            Text('Chat register ho raha hai...',
                style: jsty(size: 12.5, color: cs.onSurfaceVariant)),
          ],
        ),
      );
    }
    return ChatListScreen(session: s);
  }

  /// Info tab — wahi Information & Help body (close button ke baghair).
  /// (AppInfoBody ke andar hi Flexible + scroll hai — bahar scroll na lagayein,
  /// warna unbounded height ka RenderFlex error aata hai.)
  Widget _infoTab() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
                child: AppInfoBody(
                    userId: _mx?.userId ?? '', showClose: false)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(_dbgLine(),
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView(String msg) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, size: 48, color: cs.error),
            const SizedBox(height: 14),
            Text('Rabta nahi ho saka',
                style: jsty(
                    size: 16, weight: FontWeight.w800, color: cs.onSurface)),
            const SizedBox(height: 8),
            Text(msg,
                textAlign: TextAlign.center,
                style:
                    jsty(size: 12.5, color: cs.onSurfaceVariant, height: 1.5)),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: cs.primary,
                side: BorderSide(color: cs.outlineVariant),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
              ),
              onPressed: () {
                setState(() {
                  _loading = true;
                  _err = null;
                });
                _boot();
              },
              icon: const Icon(Icons.refresh, size: 16),
              label: Text('Dobara koshish',
                  style: jsty(size: 13, weight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content() {
    final d = _data;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          if (_netDown) _netDownCard(),
          if (_announcement(d) != null) _announcement(d)!,
          _hero(d),
          _pies(d),
          _sysAlerts(),
          if (_ui(d) == UiState.noneExpired) _expAlert(),
          if (_pray(d) != null) _pray(d)!,
          ValueListenableBuilder<AppData?>(
            valueListenable: _liveN,
            builder: (_, v, __) => _banner(v) ?? const SizedBox.shrink(),
          ),
          _watchCard(),
          if (_upd != null) _updateCard(_upd!),
        ],
      ),
    );
  }

  // C3: server na pahunche (WiFi band?) -> saaf message
  Widget _netDownCard() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.wifi_off_rounded, color: cs.onErrorContainer, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text('WiFi se connect karein',
                    style: jsty(
                        size: 13.5,
                        weight: FontWeight.w700,
                        color: cs.onErrorContainer)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- header ----------
  Widget _header() {
    final d = _data;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration:
                BoxDecoration(color: cs.primary, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: ShaderMask(
                shaderCallback: (r) => LinearGradient(
                  colors: [cs.primary, cs.secondary],
                ).createShader(r),
                child: const Text(
                  'JAAT WiFi',
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.4),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if ((d?.wx['temp'] ?? 0) != 0) _weatherPill(d!),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              (d?.mac != null && d!.mac!.length >= 5)
                  ? d.mac!.substring(d.mac!.length - 5)
                  : '—',
              style: jsty(
                  size: 11,
                  weight: FontWeight.w600,
                  color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: _openRemediation,
            icon: const Icon(Icons.help_outline_rounded, size: 22),
            tooltip: 'Remediation',
            visualDensity: VisualDensity.compact,
          ),
          const ThemeButton(),
        ],
      ),
    );
  }

  void _openRemediation() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RemediationScreen(
        data: _liveN,
        onCollect: () {
          _collectFree();
        },
        onContactAdmin: () {
          _openChat();
        },
        onReconnect: () {
          _pollInfo();
        },
      ),
    ));
  }

  Widget _weatherPill(AppData d) {
    final cs = Theme.of(context).colorScheme;
    final wx = d.wx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_decodeEntities(wx['icon'] ?? ''),
              style:
                  jsty(size: 14, weight: FontWeight.w700, color: cs.onSurface)),
          const SizedBox(width: 5),
          Text('${wx['temp']}°C',
              style:
                  jsty(size: 12, weight: FontWeight.w700, color: cs.onSurface)),
          if ((wx['label'] ?? '') != '')
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(_decodeEntities('${wx['label']}'),
                  style: jsty(size: 10, color: cs.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }

  // ---------- announcement ----------
  Widget? _announcement(AppData? d) {
    final cs = Theme.of(context).colorScheme;
    final raw = d?.ann ?? '';
    final lines = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) {
      final m = RegExp(r'^(\d+)\|(.*)$').firstMatch(l);
      final txt = (m != null ? m.group(2)!.trim() : l);
      return txt
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;');
    }).toList();
    if (lines.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        color: cs.primaryContainer,
        borderColor: cs.primary.withValues(alpha: .3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        radius: 20,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.campaign, size: 16, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(lines.join('\n'),
                  style: jsty(
                      size: 12, color: cs.onPrimaryContainer, height: 1.4)),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- ui state (single source: hero/pies/alert/banner) ----------
  UiState _ui(AppData? d) => uiStateOf(d, netFails: _netFails, lastSync: _lastSync);

  /// freeActive lekin conn != free (splash) > 8s -> har 10s khamosh
  /// freecollect (RECONNECTED), max 6. Toast NAHI.
  void _maybeSilentCollect(AppData? d) {
    if (d == null || _freeBusy) return;
    if (_ui(d) == UiState.freeActive && d.conn != 'free') {
      _freeBadSince ??= DateTime.now();
      final bad = DateTime.now().difference(_freeBadSince!).inSeconds;
      if (bad > 8 && _silentTry < 6 && (_silentT == null || !_silentT!.isActive)) {
        _silentT = Timer(const Duration(seconds: 10), () {
          _silentT = null;
          if (!mounted) return;
          _silentCollect();
        });
        _timers.add(_silentT!);
      }
    } else {
      _freeBadSince = null;
      _silentTry = 0;
      _silentT?.cancel();
      _silentT = null;
    }
  }

  Future<void> _silentCollect() async {
    if (_mac == null || _key == null || _freeBusy) return;
    // _freeBusy sirf padha jata tha, set nahi — banner ka _collectFree isi
    // dauraan chal kar do responses aapas mein clobber kar dete the.
    _freeBusy = true;
    _silentTry++;
    try {
      final r = await Api.freeCollect(_mac!, _key!);
      if (!mounted) return;
      if (r != null && (r.res == 'OK' || r.res == 'RECONNECTED')) {
        _silentTry = 0;
        _freeBadSince = null;
        if (r.free.isNotEmpty && _data != null) {
          final nd = AppData.fromJson({
            'name': _data!.name, 'mac': _data!.mac, 'sig': _data!.sig,
            'band': _data!.band, 'state': _data!.state, 'net': _data!.net,
            'wx': _data!.wx, 'ann': _data!.ann, 'bcap': _data!.bcap,
            'days': _data!.days, 'used': _data!.used, 'exp': _data!.exp,
            'pray': _data!.pray, 'free': r.free, 'conn': r.conn,
            'stale': _data!.stale,
          });
          _data = nd;
          _liveN.value = nd;
          setState(() {});
        }
      }
      _maybeSilentCollect(_data);
    } finally {
      _freeBusy = false;
    }
  }

  // ---------- hero ----------
  Widget _hero(AppData? d) {
    final cs = Theme.of(context).colorScheme;
    final ac = context.appColors;
    String statusTxt;
    Color statusColor;
    final state = d?.state;
    final us = _ui(d);
    if (us == UiState.freeActive) {
      statusTxt = d?.conn == 'free'
          ? 'Free user · Connected'
          : 'Free user · Connecting...';
      statusColor = ac.success;
    } else if (us == UiState.freeDone) {
      // Free 500MB quota khatam (kicked) / peak band — reason se message alag.
      final fReason = (d?.free is Map) ? ((d!.free['reason'] ?? '') as String) : '';
      statusTxt = fReason == 'peak'
          ? 'Peak hours (5pm-10:30pm) mein free data band'
          : 'Free data khatam — aaj ka 500MB use ho gaya';
      statusColor = cs.error;
    } else if (us == UiState.offline) {
      statusTxt = 'WiFi se connect karein';
      statusColor = cs.error;
    } else if (us == UiState.unknown) {
      statusTxt = 'Connecting...';
      statusColor = ac.success;
    } else if (state == 'expired') {
      statusTxt = 'Key expire ho gayi';
      statusColor = cs.error;
    } else if (state == 'preauth') {
      statusTxt = 'Connected · Trusted device';
      statusColor = ac.success;
    } else if (d?.net == 0) {
      statusTxt =
          'Internet Provider ki taraf se masla hai — Admin ki taraf se nahi';
      statusColor = cs.error;
    } else {
      statusTxt = 'Connected · You are authenticated';
      statusColor = ac.success;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        padding: const EdgeInsets.all(14),
        bottomLine: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 2),
          child: SettleLine(color: cs.primary),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Assalam-o-Alaikum,',
                          style: jsty(
                              size: 11.5,
                              weight: FontWeight.w600,
                              color: cs.onSurfaceVariant)),
                      Text(
                        displayName(d?.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jsty(
                            size: 20,
                            weight: FontWeight.w800,
                            color: cs.onSurface),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<_SigInfo?>(
                  valueListenable: _sigN,
                  builder: (_, si, __) {
                    final sig = si?.dbm;
                    final band = si?.band ?? '';
                    final n = sig == null
                        ? 0
                        : sig >= -55
                            ? 5
                            : sig >= -65
                                ? 4
                                : sig >= -72
                                    ? 3
                                    : sig >= -78
                                        ? 2
                                        : 1;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _signalBars(n),
                        const SizedBox(width: 6),
                        Text(sig != null ? '${sig.round()} dBm' : '—',
                            style: jsty(
                                size: 14,
                                weight: FontWeight.w700,
                                color: cs.onSurface)),
                        if (band.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: cs.secondaryContainer,
                              border: Border.all(color: cs.outlineVariant),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text('· $band',
                                style: jsty(
                                    size: 10,
                                    weight: FontWeight.w700,
                                    color: cs.onSecondaryContainer)),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                          color: statusColor.withValues(alpha: .6),
                          blurRadius: 6)
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(statusTxt,
                      style: jsty(
                          size: 11.5, color: cs.onSurfaceVariant, height: 1.3)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _signalBars(int n) {
    final cs = Theme.of(context).colorScheme;
    const heights = [6.0, 10.0, 14.0, 18.0, 22.0];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 5; i++)
          Container(
            width: 4,
            height: heights[i],
            margin: const EdgeInsets.only(left: 3),
            decoration: BoxDecoration(
              color: i < n ? cs.primary : cs.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }

  // ---------- pies ----------
  Widget _pies(AppData? d) {
    final us = _ui(d);
    if (us == UiState.freeActive || us == UiState.freeDone) return _freePies(d!);
    final cs = Theme.of(context).colorScheme;
    final state = d?.state ?? '';
    final daysSec = d?.days?.toDouble() ?? 0;
    final used = d?.used?.toDouble() ?? 0;
    const limit = 100e9;
    final daysFull = state == 'preauth' || daysSec > 86400 * 400;
    final daysFrac = daysFull ? 1.0 : (daysSec / 2592000).clamp(0.0, 1.0);
    final useFrac = (used / limit).clamp(0.0, 1.0);

    String big, small;
    double bigFont;
    if (state == 'preauth') {
      big = '✓';
      small = 'Trusted device';
      bigFont = 26;
    } else if (state == 'expired') {
      big = '0';
      small = 'days';
      bigFont = 29;
    } else if (d?.days == null) {
      big = '—';
      small = 'Key nahi mili';
      bigFont = 29;
    } else if (daysSec > 86400 * 400) {
      big = '✓';
      small = 'Zyada';
      bigFont = 26;
    } else if (daysSec > 0 && daysSec < 86400) {
      big = '${(daysSec / 3600).floor().clamp(1, 999)}';
      small = 'hours';
      bigFont = big.length > 2 ? 22 : 29;
    } else {
      big = '${(daysSec / 86400).floor()}';
      small = 'days';
      bigFont = big.length > 2 ? 22 : 29;
    }
    final cross = used > limit;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
              child: _pieCard(
            ring: WavyRing(
              progress: daysFrac,
              color: cs.primary,
              trackColor: cs.surfaceContainerHighest,
              big: big,
              small: small,
              bigFontSize: bigFont,
              textColor: cs.onSurface,
              size: 104,
            ),
            label: state == 'preauth' ? 'Account status' : 'Remaining days',
            sub: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Key expiry ',
                    style: jsty(size: 10, color: cs.onSurfaceVariant)),
                Text(
                  state == 'expired'
                      ? 'Expired'
                      : d?.exp != null
                          ? fmtDate(d!.exp!.toInt())
                          : '—',
                  style: jsty(
                      size: 10,
                      weight: FontWeight.w600,
                      color: state == 'expired' ? cs.error : cs.onSurface),
                ),
              ],
            ),
          )),
          const SizedBox(width: 8),
          Expanded(
              child: _pieCard(
            ring: WavyRing(
              progress: useFrac,
              color: cross ? cs.error : cs.primary,
              trackColor: cs.surfaceContainerHighest,
              big: '100 GB',
              small: cross ? 'limit cross' : 'limit',
              bigFontSize: 16,
              textColor: cs.onSurface,
              size: 104,
            ),
            label: used != 0 ? fmtBytes(used) : '—',
            sub: Text('Data usage',
                style: jsty(size: 10, color: cs.onSurfaceVariant)),
          )),
        ],
      ),
    );
  }

  // C4: free user ke pies — left = aaj ka time baqi, right = 500MB usage
  Widget _freePies(AppData d) {
    final cs = Theme.of(context).colorScheme;
    final f = d.free;
    final used = ((f['used'] ?? 0) as num).toDouble();
    final limit = ((f['limit'] ?? 524288000) as num).toDouble();
    final leftBytes = ((f['left_bytes'] ?? 0) as num).toDouble();
    final leftSec = ((f['left_secs'] ?? 0) as num).toInt();
    final reason = (f['reason'] ?? '') as String;
    final pct = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    final over = used > limit;
    final mb = (used / 1048576).round();
    final limMb = (limit / 1048576).round();
    final leftMb = (leftBytes / 1048576).round();
    final fh = leftSec ~/ 3600, fm = (leftSec % 3600) ~/ 60;
    final timeTxt = fh > 0 ? '${fh}h ${fm}m' : '${fm}m';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
              child: _pieCard(
            ring: WavyRing(
              progress: leftSec > 0 ? 1.0 : 0.0,
              color: cs.primary,
              trackColor: cs.surfaceContainerHighest,
              big: timeTxt,
              small: 'baqi',
              bigFontSize: timeTxt.length > 4 ? 18 : 24,
              textColor: cs.onSurface,
              size: 104,
            ),
            label: 'Aaj ka time',
            sub: Text(reason == 'peak' ? 'Peak end tak (10:30)' : 'Aaj raat 12 baje tak',
                style: jsty(size: 10, color: cs.onSurfaceVariant)),
          )),
          const SizedBox(width: 8),
          Expanded(
              child: _pieCard(
            ring: WavyRing(
              progress: pct,
              color: over ? cs.error : cs.primary,
              trackColor: cs.surfaceContainerHighest,
              big: '$limMb MB',
              small: 'limit',
              bigFontSize: 16,
              textColor: cs.onSurface,
              size: 104,
            ),
            label: '$mb MB used · $leftMb MB baqi',
            sub: Text(over ? 'limit cross' : 'Data usage',
                style: jsty(
                    size: 10,
                    color: over ? cs.error : cs.onSurfaceVariant)),
          )),
        ],
      ),
    );
  }

  Widget _pieCard(
      {required Widget ring, required String label, required Widget sub}) {
    final cs = Theme.of(context).colorScheme;
    return M3Card(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: Column(
        children: [
          ring,
          const SizedBox(height: 3),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                jsty(size: 11.5, weight: FontWeight.w700, color: cs.onSurface),
          ),
          const SizedBox(height: 2),
          sub,
        ],
      ),
    );
  }

  // ---------- system alerts ----------
  Widget _sysAlerts() {
    final cs = Theme.of(context).colorScheme;
    final expired = _data?.state == 'expired';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('SYSTEM ALERTS'),
            const SizedBox(height: 5),
            _alerts.isEmpty
                ? Text(expired ? '' : 'Abhi koi message nahi',
                    style: jsty(size: 11.5, color: cs.onSurfaceVariant))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final a in _alerts) _alertRow(a),
                    ],
                  ),
          ],
        ),
      ),
    );
  }

  Widget _alertRow(AlertItem a) {
    final cs = Theme.of(context).colorScheme;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final left = a.exp != null ? a.exp! - nowSec : null;
    final active = left == null || left > 0;
    if (!active) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text.rich(
        TextSpan(
          text: '🔔 ${a.msg}',
          style: jsty(size: 11.5, color: cs.onSurface),
          children: [
            if (left != null && left > 0)
              TextSpan(
                text: '\n⏳ ${durLabel(left)} baqi',
                style: jsty(size: 10, color: cs.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }

  Widget _expAlert() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        color: cs.errorContainer,
        borderColor: cs.error.withValues(alpha: .3),
        padding: const EdgeInsets.all(14),
        radius: 24,
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber, size: 16, color: cs.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      'Aap ki key expire ho chuki hai. Naya voucher lene ke liye Admin ko message karein.',
                      style: jsty(
                          size: 12.5, color: cs.onErrorContainer, height: 1.5)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                ),
                onPressed: _openChat,
                child: Text('Admin ko message karein',
                    style: jsty(size: 12.5, weight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- namaz ----------
  /// Server ka "17:05" / "5:05" -> "5:05 PM" (12-hour, jaisa pehle tha).
  /// 24-hour ya "5:05 AM" jaisi string aaye to waisi hi wapas (safe).
  static String _pray12(String raw) {
    final s = raw.trim();
    final t = s.split(':');
    if (t.length != 2) return s;
    final h = int.tryParse(t[0].trim());
    final m = int.tryParse(t[1].trim());
    if (h == null || m == null || h > 23 || m > 59) return s;
    final ap = h < 12 ? 'AM' : 'PM';
    var hh = h % 12;
    if (hh == 0) hh = 12;
    return '$hh:${m.toString().padLeft(2, '0')} $ap';
  }

  Widget? _pray(AppData? d) {
    final cs = Theme.of(context).colorScheme;
    final p = d?.pray ?? {};
    if (p['Fajr'] == null) return null;
    const order = ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'];
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    String? next;
    var nextMin = 1 << 30;
    for (final k in order) {
      final t = (p[k] as String? ?? '').split(':');
      if (t.length == 2) {
        final h = int.tryParse(t[0]);
        final m = int.tryParse(t[1]);
        if (h != null && m != null) {
          final mm = h * 60 + m;
          if (mm > nowMin && mm < nextMin) {
            nextMin = mm;
            next = k;
          }
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SectionTitle('NAMAZ AUQAAT'),
                Text(
                  next != null
                      ? '$next · ${(nextMin - nowMin) ~/ 60}h ${(nextMin - nowMin) % 60}m baaqi'
                      : 'Fajr kal ${_pray12(p['Fajr'] as String? ?? '')}',
                  style: jsty(
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final k in order)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: k == next
                            ? cs.primaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Text(k.toUpperCase(),
                              style: jsty(
                                  size: 9.5,
                                  weight: FontWeight.w700,
                                  color: k == next
                                      ? cs.onPrimaryContainer
                                      : cs.onSurfaceVariant,
                                  letterSpacing: 0.3)),
                          const SizedBox(height: 2),
                          Text(_pray12(p[k] as String? ?? '--'),
                              style: jsty(
                                  size: 11.5,
                                  weight: FontWeight.w800,
                                  color: k == next
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- free daily data card (server state se) ----------
  // State sirf server deta hai (info -> free): none | active | done.
  // Paid (state == 'active') par card poora chhup jata hai.
  bool _freeBusy = false;


  // banner ki poori UI FreeBanner (ui_state.dart) se — yahan sirf delegate.
  Widget? _banner(AppData? d) {
    if (d == null) return null;
    return FreeBanner(
      d: d,
      freeBusy: _freeBusy,
      onCollect: _collectFree,
      onChat: _openChat,
    );
  }

  String _dbgLine() {
    final d = _data;
    final syncTxt =
        _lastSync == null ? '—' : '${DateTime.now().difference(_lastSync!).inSeconds}s';
    return 'build $kAppVersion $kBuildSha · sync $syncTxt pehle · conn ${d?.conn ?? '—'} · free.st ${d?.free['st'] ?? '—'} · stale ${d?.stale ?? '—'}';
  }

  Future<void> _collectFree() async {
    if (_freeBusy || _mac == null || _key == null) return;
    setState(() => _freeBusy = true);
    FreeResult? r;
    try {
      r = await Api.freeCollect(_mac!, _key!);
    } finally {
      if (mounted) setState(() => _freeBusy = false);
    }
    if (!mounted) return;
    final res = r?.res ?? 'ERR';
    // Toast sirf pehli baar OK par (C1) — RECONNECTED par khamosh.
    if (res == 'OK') {
      _justCollected = true;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('+500MB mil gaya'),
        duration: Duration(seconds: 3),
      ));
    } else if (res == 'ALREADY') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Aaj ka free already collect ho chuka — kal phir aayein'),
        duration: Duration(seconds: 3),
      ));
    } else if (res == 'PAID') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Aap paid user hain'),
        duration: Duration(seconds: 3),
      ));
    } else if (res == 'PEAK') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Free data peak hours mein band — shaam 5 se raat 10:30 (uske baad collect karein)'),
        duration: Duration(seconds: 4),
      ));
    } else if (res == 'ERR') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Collect nahi hua — dobara koshish karein'),
        duration: Duration(seconds: 3),
      ));
    }
    // foran UI (C2): response ka free/conn object seedha lagao, phir 2s poll.
    if (r != null && r.free.isNotEmpty) {
      final nd = AppData.fromJson({
        'name': _data?.name,
        'mac': _data?.mac,
        'sig': _data?.sig,
        'band': _data?.band,
        'state': _data?.state,
        'net': _data?.net,
        'wx': _data?.wx ?? const {},
        'ann': _data?.ann,
        'bcap': _data?.bcap,
        'days': _data?.days,
        'used': _data?.used,
        'exp': _data?.exp,
        'pray': _data?.pray ?? const {},
        'free': r.free,
        'conn': r.conn,
        'stale': _data?.stale,
      });
      setState(() => _data = nd);
    }
    _retimer();
    await _pollInfo(); // tasdeeq + fresh
  }

  /// Watch / Videos card — server ke video server (8093) ki native screen.
  /// Bottom-nav redesign mein button reh gaya tha; ab wapas laga diya.
  Widget _watchCard() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cs.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const WatchScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.secondary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.play_circle_fill_rounded,
                      color: cs.onSecondary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Watch / Videos',
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onSecondaryContainer)),
                      const SizedBox(height: 2),
                      Text(
                        'News · Naat · Cartoon — dekhein',
                        style: TextStyle(
                            fontSize: 12, color: cs.onSecondaryContainer),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    color: cs.onSecondaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- update ----------
  Widget _updateCard(UpdateInfo u) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: M3Card(
        padding: const EdgeInsets.all(16),
        borderColor: cs.primary.withValues(alpha: .5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('NEW APP AVAILABLE'),
            const SizedBox(height: 10),
            Text(
                'New version ${u.name} available.${u.notes != null ? ' ${u.notes}' : ''}',
                style: jsty(size: 11.5, color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            if (_updating) ...[
              Row(
                children: [
                  Icon(Icons.download_rounded, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Text('Downloading…',
                      style: jsty(size: 12.5, weight: FontWeight.w600)),
                  const Spacer(),
                  Text(
                      _updateTotal > 0
                          ? '${(_updateProgress * 100).round()}%'
                          : '${(_updateBytes / 1048576).toStringAsFixed(1)} MB',
                      style: jsty(size: 12.5, weight: FontWeight.w700,
                          color: cs.primary)),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 10,
                  child: _updateProgress > 0
                      ? LinearProgressIndicator(
                          value: _updateProgress,
                          backgroundColor: cs.secondaryContainer,
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(999),
                        )
                      : LinearProgressIndicator(
                          backgroundColor: cs.secondaryContainer,
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () =>
                      _apkReady ? _installCached(u) : _downloadUpdate(u),
                  icon: Icon(
                      _apkReady ? Icons.install_mobile_rounded : Icons.system_update_rounded,
                      size: 18),
                  label: Text(_apkReady ? 'Install karein' : 'Update abhi karein',
                      style: jsty(size: 13.5, weight: FontWeight.w700)),
                ),
              ),
            if (_updateError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_updateError!,
                    style: jsty(size: 11.5, color: cs.error)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openChats() async {
    if (_mx == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chat register ho raha hai...')),
      );
      await _warmupMatrix();
      if (_mx == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content:
                      Text('Chat register nahi ho saki — dobara koshish karein')));
        }
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatListScreen(session: _mx!),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _openChat() async {
    if (_mx == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chat register ho raha hai...')),
      );
      await _warmupMatrix();
      if (_mx == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content:
                    Text('Chat register nahi ho saki — dobara koshish karein')),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(session: _mx!),
    ));
    // chat band hua — read receipt chat mein bheji gayi (markRead), isliye
    // SyncService ka unread foran 0 hai; yahan sirf UI sync karo.
    if (mounted) {
      setState(() => _badge = SyncService.I.unread.value);
    }
  }
}

// Live signal (dBm + band) — ValueNotifier ke liye chhota immutable wrapper.
class _SigInfo {
  final num? dbm;
  final String? band;
  _SigInfo(this.dbm, this.band);
}

// splash.html se aane wale HTML entities decode karo (Flutter Text unhe nahi
// samajhta — "&#9729;" literally dikhta tha). Numeric (&#NNNN;) + common named.
String _decodeEntities(String s) {
  if (s.isEmpty) return s;
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' '
  };
  return s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final cp = int.tryParse(m.group(1)!);
    return (cp != null && cp > 0) ? String.fromCharCode(cp) : m.group(0)!;
  }).replaceAllMapped(RegExp(r'&([a-zA-Z]+);'), (m) {
    return named[m.group(1)] ?? m.group(0)!;
  });
}
